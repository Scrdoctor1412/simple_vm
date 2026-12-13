import { spawn } from 'node:child_process';
import { once } from 'node:events';
import { createReadStream } from 'node:fs';
import { mkdir, mkdtemp, rm, stat, writeFile } from 'node:fs/promises';
import { createServer } from 'node:http';
import { cpus, platform, release, tmpdir, totalmem } from 'node:os';
import { dirname, extname, join, resolve, sep } from 'node:path';
import { fileURLToPath } from 'node:url';

const root = fileURLToPath(new URL('../', import.meta.url));
const args = new Map(
  process.argv.slice(2).map((argument) => {
    const match = /^--([^=]+)=(.+)$/.exec(argument);
    if (!match) throw new Error('Expected --name=value: ' + argument);
    return [match[1], match[2]];
  }),
);
const web = args.has('build-dir')
  ? resolve(args.get('build-dir'))
  : resolve(root, 'build/web');
const chrome = args.get('chrome') ?? process.env.CHROME_EXECUTABLE ?? 'chrome';
const output = resolve(args.get('output') ?? join(root, 'results/web-profile.json'));
const query = new URLSearchParams();
for (const key of ['library', 'scenario', 'repeat', 'warm', 'frames']) {
  if (args.has(key)) query.set(key, args.get(key));
}

const types = new Map([
  ['.html', 'text/html'],
  ['.js', 'text/javascript'],
  ['.json', 'application/json'],
  ['.wasm', 'application/wasm'],
  ['.ttf', 'font/ttf'],
  ['.woff2', 'font/woff2'],
  ['.png', 'image/png'],
]);

await stat(join(web, 'index.html'));
const server = createServer(async (request, response) => {
  try {
    const url = new URL(request.url, 'http://127.0.0.1');
    const path = resolve(web, '.' + decodeURIComponent(url.pathname === '/' ? '/index.html' : url.pathname));
    if (!path.startsWith(web + sep) || !(await stat(path)).isFile()) {
      response.writeHead(404).end();
      return;
    }
    response.writeHead(200, {
      'Content-Type': types.get(extname(path)) ?? 'application/octet-stream',
      'Cache-Control': 'no-store',
    });
    createReadStream(path).pipe(response);
  } catch {
    response.writeHead(404).end();
  }
});

server.listen(0, '127.0.0.1');
await once(server, 'listening');
const port = server.address().port;
const profile = await mkdtemp(join(tmpdir(), 'simple-vm-bench-'));
const browser = spawn(chrome, [
  '--headless=new',
  '--remote-debugging-port=0',
  '--user-data-dir=' + profile,
  '--window-size=1280,900',
  '--no-first-run',
  '--no-default-browser-check',
  'about:blank',
], { stdio: ['ignore', 'ignore', 'pipe'], windowsHide: true });

const trials = [];
let socket;
let version;
let viewport;
let beforeNavigation;
let afterGc;
let completed = false;
let chromeErrors = '';
let timeout;

try {
  const ready = new Promise((accept, reject) => {
    browser.once('error', reject);
    browser.once('exit', (code) => reject(new Error('Chrome exited with ' + code)));
    browser.stderr.on('data', (chunk) => {
      chromeErrors = (chromeErrors + chunk).slice(-4096);
      const match = /DevTools listening on ws:\/\/127\.0\.0\.1:(\d+)/.exec(chromeErrors);
      if (match) accept(Number(match[1]));
    });
  });
  const startupTimeout = setTimeout(() => browser.kill(), 15000);
  const debugPort = await ready.finally(() => clearTimeout(startupTimeout));
  const debugOrigin = 'http://127.0.0.1:' + debugPort;
  version = await (await fetch(debugOrigin + '/json/version')).json();
  const pages = await (await fetch(debugOrigin + '/json/list')).json();
  socket = new WebSocket(pages.find((page) => page.type === 'page').webSocketDebuggerUrl);

  const pending = new Map();
  let nextId = 0;
  function send(method, params = {}) {
    const id = ++nextId;
    return new Promise((accept, reject) => {
      pending.set(id, { accept, reject });
      socket.send(JSON.stringify({ id, method, params }));
    });
  }

  const finished = new Promise((accept, reject) => {
    timeout = setTimeout(() => reject(new Error('Benchmark timed out')), 12 * 60 * 1000);
    socket.addEventListener('message', ({ data }) => {
      const event = JSON.parse(data);
      if (event.id) {
        const handler = pending.get(event.id);
        pending.delete(event.id);
        if (event.error) handler?.reject(new Error(event.error.message));
        else handler?.accept(event.result);
        return;
      }
      if (event.method === 'Runtime.exceptionThrown') {
        const detail = event.params.exceptionDetails;
        reject(new Error(detail.exception?.description ?? detail.text));
        return;
      }
      if (event.method !== 'Runtime.consoleAPICalled') return;
      const message = event.params.args.map((argument) => argument.value ?? '').join(' ');
      if (message.startsWith('SIMPLE_VM_BENCH_RESULT ')) {
        const trial = JSON.parse(message.slice('SIMPLE_VM_BENCH_RESULT '.length));
        trials.push(trial);
        console.log(trial.library, trial.scenario, trial.trial, trial.rebuilds);
      }
      if (message.startsWith('SIMPLE_VM_BENCH_ERROR ')) reject(new Error(message));
      if (message === 'SIMPLE_VM_BENCH_COMPLETE') accept();
    });
    socket.addEventListener('error', () => reject(new Error('Chrome debugging connection failed')));
    socket.addEventListener('close', () => reject(new Error('Chrome debugging connection closed')));
  });
  // Console errors can arrive while the setup commands are still pending.
  finished.catch(() => {});
  await once(socket, 'open');
  await send('Runtime.enable');
  beforeNavigation = await send('Runtime.getHeapUsage');
  await send('Page.navigate', { url: 'http://127.0.0.1:' + port + '/?' + query });
  await finished;
  const metrics = await send('Runtime.evaluate', {
    expression: '({ width: innerWidth, height: innerHeight, devicePixelRatio })',
    returnByValue: true,
  });
  viewport = metrics.result.value;
  const mismatch = trials.find((trial) =>
    trial.expectedRebuilds !== undefined && trial.rebuilds !== trial.expectedRebuilds,
  );
  if (mismatch) {
    throw new Error('Unexpected rebuild count: ' + JSON.stringify({
      library: mismatch.library,
      scenario: mismatch.scenario,
      actual: mismatch.rebuilds,
      expected: mismatch.expectedRebuilds,
    }));
  }
  await send('HeapProfiler.collectGarbage');
  afterGc = await send('Runtime.getHeapUsage');
  completed = true;
} catch (error) {
  process.exitCode = 1;
  console.error(error);
  if (trials.length === 0) console.error(chromeErrors);
} finally {
  clearTimeout(timeout);
  socket?.close();
  if (browser.pid && browser.exitCode === null && browser.signalCode === null) {
    browser.kill();
    await once(browser, 'exit');
  }
  server.close();
  await mkdir(dirname(output), { recursive: true });
  await writeFile(output, JSON.stringify({
    completed,
    capturedAt: new Date().toISOString(),
    machine: {
      platform: platform(),
      osRelease: release(),
      cpu: cpus()[0]?.model,
      logicalCpus: cpus().length,
      ramBytes: totalmem(),
      browser: version?.Browser,
      requestedWindowSize: '1280x900',
      viewport,
    },
    settings: Object.fromEntries(query),
    javascriptHeap: { beforeNavigation, afterGc },
    trials,
  }, null, 2) + '\n');
  await rm(profile, { recursive: true, force: true, maxRetries: 5 }).catch(() => {});
  console.log('Benchmark samples saved to ' + output);
}
