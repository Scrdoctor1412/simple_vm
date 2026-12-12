# SimpleVM benchmarks

Use Flutter 3.50.3, Chrome, and Node.js 22 or later. The benchmark package's
lockfile records all comparison dependencies.

```sh
flutter pub get
flutter build web --profile --no-web-resources-cdn
node tool/run-web.mjs --chrome=/path/to/chrome
dart --enable-vm-service=0 run tool/core_benchmark.dart results/dart-vm.json
```

Run these commands from `benchmark/`. The web runner defaults to nine
adapters, six scenarios, three repetitions, twelve warm-up frames, and 48
sample frames per trial. It rotates adapter order across repetitions. Pass
`--library=simpleVm,valueNotifier`, `--scenario=largeTree,fanout`,
`--frames=120`, or `--output=/path/to/result.json` to change the run.

The adapters cover SimpleVM, local `setState`, `ValueNotifier`,
`ChangeNotifier`, Provider, GetX, Riverpod, Cubit, and Signals Flutter. They
render equal-sized leaves with the same subscriptions per scenario. The
high-rate workload writes 16 cells per frame. The streaming workload sends
the same writes through a Dart stream. Wall timings cover writes through the
end of the Flutter frame. Reported engine timings come from Flutter where
available. The dynamic workload deliberately measures the same two-level
subscription shape in every adapter.

The local web screening budgets are a median trial P95 wall sample of
16.7 ms for sparse, large tree, high-rate, and streaming scenarios and
33.3 ms for 1,000-subscriber fanout and shared branch changes. Require exact
rebuild counts where the harness lists `expectedRebuilds`. These thresholds
use 60 Hz and 30 Hz frame budgets for two different kinds of workloads.
Throughput varies with the machine's frame pacing and renderer.

The web runner writes frame samples and browser and machine configuration to
`results/web-profile.json`. The Dart VM runner covers dynamic subscriptions,
immutable 10k-item copies, cross-VM propagation, and repeated construction and
disposal. The VM run includes JIT warm-up, allocation profiles, and GC
events. GC wall time is the union of recorded GC timeline intervals during
the measured workload, including concurrent GC. The browser heap snapshots
bracket a whole run and measure aggregate browser heap use.

## Windows profile

With the Visual Studio C++ desktop workload installed, generate a Windows
runner from a clean checkout of `benchmark/` and run the same adapters.

```powershell
flutter create --no-pub --platforms=windows --project-name=simple_vm_benchmark .
flutter pub get
flutter build windows --profile --no-pub
$output = Join-Path (Get-Location) 'results\windows-profile.jsonl'
$app = 'build\windows\x64\runner\Profile\simple_vm_benchmark.exe'
Start-Process -FilePath $app -ArgumentList ('"--output=' + $output + '"'),'--frames=24' -WindowStyle Hidden -Wait
```

The executable writes one JSON line per trial to the output path and exits
when the run is done. The command uses the same warm-up and repetitions as
the Chrome profile, with 24 sample frames per trial.
