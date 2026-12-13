import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

import 'adapters.dart';
import 'result_output.dart' if (dart.library.io) 'result_output_native.dart';

enum Scenario {
  sparse(1000, 100, 1),
  largeTree(10000, 1000, 1),
  fanout(1000, 1000, 1),
  highRate(1000, 100, 16),
  streaming(1000, 100, 16),
  dynamicBranch(10000, 1000, 1),
  dynamicDirect(10000, 1000, 1);

  const Scenario(this.cells, this.observers, this.writesPerFrame);

  final int cells;
  final int observers;
  final int writesPerFrame;

  bool get changesBranch => this == dynamicBranch || this == dynamicDirect;

  bool supports(Library library) =>
      this != dynamicDirect || library == Library.simpleVm;
}

const _branchPeriod = 8;
const _engineCommit = String.fromEnvironment('SIMPLE_VM_ENGINE_COMMIT');

void main(List<String> arguments) {
  WidgetsFlutterBinding.ensureInitialized();
  final settings = {
    ...Uri.base.queryParameters,
    for (final argument in arguments)
      if (argument.startsWith('--') && argument.contains('='))
        argument.substring(2, argument.indexOf('=')): argument.substring(
          argument.indexOf('=') + 1,
        ),
  };
  runApp(_Benchmark(settings));
}

class _Benchmark extends StatefulWidget {
  const _Benchmark(this.settings);

  final Map<String, String> settings;

  @override
  State<_Benchmark> createState() => _BenchmarkState();
}

class _BenchmarkState extends State<_Benchmark> {
  final _scheduler = SchedulerBinding.instance;
  Widget _content = const Text('Preparing benchmark…');
  int _builds = 0;
  String _status = '';

  @override
  void initState() {
    super.initState();
    _scheduler.addPostFrameCallback((_) => unawaited(_run()));
  }

  Future<void> _run() async {
    final query = widget.settings;
    final output = ResultOutput(query);
    try {
      final libraries = _parseEnum(query['library'], Library.values);
      final scenarios = _parseEnum(query['scenario'], Scenario.values);
      if (!scenarios.any((scenario) => libraries.any(scenario.supports))) {
        throw ArgumentError('dynamicDirect requires library=simpleVm.');
      }
      final repeat = _parsePositive(query['repeat'], 3);
      final warm = _parsePositive(query['warm'], 12);
      final frames = _parsePositive(query['frames'], 48);
      for (var trial = 0; trial < repeat && mounted; trial++) {
        for (final scenario in scenarios) {
          // Rotate run order so each framework can run first.
          for (var offset = 0; offset < libraries.length; offset++) {
            if (!mounted) return;
            final library = libraries[(offset + trial) % libraries.length];
            if (!scenario.supports(library)) continue;
            final result = await _measure(
              library,
              scenario,
              trial,
              warm,
              frames,
            );
            output.record(result);
            debugPrintSynchronously(
              'SIMPLE_VM_BENCH_RESULT ${jsonEncode(result)}',
            );
          }
        }
      }
      debugPrintSynchronously('SIMPLE_VM_BENCH_COMPLETE');
      if (mounted) setState(() => _status = 'Benchmark complete');
      await output.finish(success: true);
    } catch (error, stack) {
      debugPrintSynchronously('SIMPLE_VM_BENCH_ERROR $error\n$stack');
      if (mounted) setState(() => _status = 'Benchmark failed');
      await output.finish(success: false);
    }
  }

  Future<Map<String, Object>> _measure(
    Library library,
    Scenario scenario,
    int trial,
    int warm,
    int frames,
  ) async {
    final lifetime = Stopwatch()..start();
    final adapter = createAdapter(library, scenario.cells);
    var removed = false;
    try {
      final grid = adapter.wrap(
        SingleChildScrollView(
          child: Wrap(
            children: [
              for (var index = 0; index < scenario.observers; index++)
                _observer(adapter, scenario, index),
            ],
          ),
        ),
      );
      setState(() {
        _status = '${library.name} / ${scenario.name}';
        _content = KeyedSubtree(key: ObjectKey(adapter), child: grid);
      });
      await _scheduler.endOfFrame;
      final startupUs = lifetime.elapsedMicroseconds;

      int indexAt(int frame, int offset) => switch (scenario) {
        Scenario.fanout => 0,
        Scenario.dynamicBranch || Scenario.dynamicDirect
            when frame % _branchPeriod == 0 =>
          scenario.cells - 1,
        Scenario.dynamicBranch || Scenario.dynamicDirect =>
          ((frame ~/ _branchPeriod + 1) % 2) * scenario.observers +
              frame % scenario.observers,
        _ => (frame * scenario.writesPerFrame + offset) % scenario.observers,
      };

      for (var frame = 0; frame < warm; frame++) {
        await _writeFrame(adapter, scenario, frame, indexAt);
        await _scheduler.endOfFrame;
      }

      final timings = <int, FrameTiming>{};
      final measuredFrameNumbers = <int>{};
      void collect(List<FrameTiming> batch) {
        for (final timing in batch) {
          timings[timing.frameNumber] = timing;
        }
      }

      final frameUs = <int>[];
      final writeUs = <int>[];
      final startBuilds = _builds;
      _scheduler.addTimingsCallback(collect);
      try {
        for (var frame = warm; frame < warm + frames; frame++) {
          final clock = Stopwatch()..start();
          await _writeFrame(adapter, scenario, frame, indexAt);
          writeUs.add(clock.elapsedMicroseconds);
          await _scheduler.endOfFrame;
          frameUs.add(clock.elapsedMicroseconds);
          measuredFrameNumbers.add(
            _scheduler.platformDispatcher.frameData.frameNumber,
          );
        }
        if (!measuredFrameNumbers.every(timings.containsKey)) {
          // Flutter delivers raster timings asynchronously in batches.
          await Future<void>.delayed(const Duration(milliseconds: 1100));
        }
      } finally {
        _scheduler.removeTimingsCallback(collect);
      }
      final measuredTimings = [
        for (final number in measuredFrameNumbers) ?timings[number],
      ];
      final buildCount = _builds - startBuilds;
      final expectedBuilds = _expectedRebuilds(scenario, warm, frames);
      if (buildCount != expectedBuilds) {
        throw StateError(
          '${library.name}/${scenario.name} rebuilt $buildCount leaves, '
          'expected $expectedBuilds.',
        );
      }
      lifetime.reset();
      setState(() => _content = const SizedBox.shrink());
      removed = true;
      await _scheduler.endOfFrame;
      await adapter.dispose();

      final ops = frames * scenario.writesPerFrame;
      return {
        'library': library.name,
        'scenario': scenario.name,
        'trial': trial,
        if (_engineCommit.isNotEmpty) 'engineCommit': _engineCommit,
        'mode': kProfileMode
            ? 'profile'
            : kReleaseMode
            ? 'release'
            : 'debug',
        'cells': scenario.cells,
        'observers': scenario.observers,
        'warmFrames': warm,
        'sampleFrames': frames,
        'writes': ops,
        'rebuilds': buildCount,
        'expectedRebuilds': expectedBuilds,
        'startupUs': startupUs,
        'unmountAndDisposeUs': lifetime.elapsedMicroseconds,
        'writesPerSecond': ops * 1000000 ~/ math.max(1, frameUs.reduce(_add)),
        'writeUs': _distribution(writeUs),
        'frameWallUs': _distribution(frameUs),
        'engineSampleFrames': measuredTimings.length,
        if (measuredTimings.isNotEmpty) ...{
          'engineBuildUs': _distribution([
            for (final timing in measuredTimings)
              timing.buildDuration.inMicroseconds,
          ]),
          'engineRasterUs': _distribution([
            for (final timing in measuredTimings)
              timing.rasterDuration.inMicroseconds,
          ]),
          'engineTotalUs': _distribution([
            for (final timing in measuredTimings)
              timing.totalSpan.inMicroseconds,
          ]),
        },
      };
    } finally {
      if (!removed) {
        if (mounted) {
          setState(() => _content = const SizedBox.shrink());
          await _scheduler.endOfFrame;
        }
        await adapter.dispose();
      }
    }
  }

  Widget _observer(Adapter adapter, Scenario scenario, int index) {
    Widget render(int value) {
      _builds++;
      return SizedBox(width: 72, height: 20, child: Text('$value'));
    }

    return switch (scenario) {
      Scenario.fanout => adapter.observe(0, render),
      Scenario.dynamicBranch => adapter.observe(
        scenario.cells - 1,
        (gate) =>
            adapter.observe((gate % 2) * scenario.observers + index, render),
      ),
      Scenario.dynamicDirect => adapter.observeBranch!(
        scenario.cells - 1,
        index,
        scenario.observers + index,
        render,
      ),
      _ => adapter.observe(index, render),
    };
  }

  Future<void> _writeFrame(
    Adapter adapter,
    Scenario scenario,
    int frame,
    int Function(int, int) indexAt,
  ) async {
    final offsets = Iterable<int>.generate(scenario.writesPerFrame);
    void write(int offset) {
      final value = scenario.changesBranch && frame % _branchPeriod == 0
          ? frame ~/ _branchPeriod + 1
          : frame * scenario.writesPerFrame + offset + 1;
      adapter.write(indexAt(frame, offset), value);
    }

    if (scenario == Scenario.streaming) {
      await for (final offset in Stream.fromIterable(offsets)) {
        write(offset);
      }
    } else {
      offsets.forEach(write);
    }
  }

  @override
  Widget build(BuildContext context) => Directionality(
    textDirection: TextDirection.ltr,
    child: ColoredBox(
      color: const Color(0xFFFFFFFF),
      child: DefaultTextStyle(
        style: const TextStyle(color: Color(0xFF141414), fontSize: 14),
        child: Column(
          children: [
            Text(_status),
            Expanded(child: _content),
          ],
        ),
      ),
    ),
  );
}

int _add(int a, int b) => a + b;

int _expectedRebuilds(Scenario scenario, int warm, int frames) {
  final writes = frames * scenario.writesPerFrame;
  if (scenario == Scenario.fanout) return writes * scenario.observers;
  if (scenario.changesBranch) {
    final switches =
        (warm + frames - 1) ~/ _branchPeriod - (warm - 1) ~/ _branchPeriod;
    return writes + switches * (scenario.observers - 1);
  }
  return writes;
}

List<T> _parseEnum<T extends Enum>(String? input, List<T> options) =>
    input == null
    ? options
    : [for (final name in input.split(',')) options.byName(name)];

int _parsePositive(String? input, int fallback) =>
    input == null ? fallback : math.max(1, int.parse(input));

Map<String, Object> _distribution(List<int> points) {
  final sorted = [...points]..sort();
  int percentile(int percent) =>
      sorted[(sorted.length * percent / 100).ceil() - 1];
  return {
    'p50': percentile(50),
    'p95': percentile(95),
    'p99': percentile(99),
    'samples': points,
  };
}
