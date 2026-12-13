import 'dart:async';
import 'dart:convert';
import 'dart:developer' as developer;
import 'dart:io';
import 'dart:math' as math;

// These benchmarks exercise the Dart engine without starting Flutter.
// ignore: implementation_imports
import 'package:simple_vm/src/core/state.dart';
// ignore: implementation_imports
import 'package:simple_vm/src/core/view_model.dart';
// ignore: implementation_imports
import 'package:simple_vm/src/reactive/tracking.dart';
import 'package:vm_service/vm_service.dart';
import 'package:vm_service/vm_service_io.dart';

typedef _Workload = int Function(int repetitions);

const _trackedClasses = {
  'ReactiveObserver',
  'ReactiveNode',
  'SimpleState',
  '_Source',
};

Future<void> main(List<String> args) async {
  final output = File(args.firstOrNull ?? 'results/dart-vm.json');
  final uri = (await developer.Service.getInfo()).serverWebSocketUri;
  if (uri == null) {
    throw StateError('Run with dart --enable-vm-service=0.');
  }
  final service = await vmServiceConnectUri(uri.toString());
  final vm = await service.getVM();
  final mainIsolate = vm.isolates!.singleWhere(
    (isolate) => isolate.name == 'main',
  );
  final id = mainIsolate.id!;
  try {
    await service.streamListen('GC');
    await service.setVMTimelineFlags(['GC']);
    final cases = <String, (_Workload, int)>{
      'dynamicDependencies': (_dynamic, 10000),
      'largeImmutableSnapshot': (_immutable, 1000),
      'crossViewModelPropagation': (_crossViewModel, 100000),
      'createAndDispose': (_lifecycle, 25000),
    };
    final results = <Map<String, Object?>>[];
    for (final entry in cases.entries) {
      final (run, repetitions) = entry.value;
      run(repetitions ~/ 10);
      for (var trial = 0; trial < 3; trial++) {
        final gcEvents = <Event>[];
        final subscription = service.onGCEvent.listen(gcEvents.add);
        final before = await service.getAllocationProfile(id, gc: true);
        await service.getAllocationProfile(id, reset: true);
        gcEvents.clear();
        final timelineStart = developer.Timeline.now;
        final clock = Stopwatch()..start();
        final verified = run(repetitions);
        clock.stop();
        final timelineEnd = developer.Timeline.now;
        final rss = ProcessInfo.currentRss;
        final lived = await service.getAllocationProfile(id);
        await subscription.cancel();
        final after = await service.getAllocationProfile(id, gc: true);
        final timeline = await service.getVMTimeline(
          timeOriginMicros: timelineStart,
          timeExtentMicros: timelineEnd - timelineStart,
        );
        final intervals = _gcIntervals(
          timeline,
          timelineStart,
          timelineEnd,
          mainIsolate.isolateGroupId,
        );
        final gcWallUs = _unionOf(intervals);
        final allocations = _sum(lived, (item) => item.instancesAccumulated);
        final beforeClasses = _liveClasses(before);
        final afterClasses = _liveClasses(after);
        results.add({
          'workload': entry.key,
          'trial': trial,
          'operations': repetitions,
          'lookupChecksum': verified,
          'elapsedUs': clock.elapsedMicroseconds,
          'processRssBytes': rss,
          'heapBeforeBytes': before.memoryUsage?.heapUsage,
          'heapAfterGcBytes': after.memoryUsage?.heapUsage,
          'allocatedBytes': _sum(lived, (item) => item.accumulatedSize),
          'allocatedObjects': allocations,
          'allocatedObjectsPerSecond':
              allocations * 1000000 ~/ math.max(1, clock.elapsedMicroseconds),
          'gcWallUs': gcWallUs,
          'gcWallPercent': 100 * gcWallUs / (timelineEnd - timelineStart),
          'gcTimeline': [
            for (final (name, start, end) in intervals)
              {
                'name': name,
                'offsetUs': start - timelineStart,
                'durationUs': end - start,
              },
          ],
          'liveClassesBefore': beforeClasses,
          'liveClassesAfterGc': afterClasses,
          'retainedClassDelta': {
            for (final name in _trackedClasses)
              name: (afterClasses[name] ?? 0) - (beforeClasses[name] ?? 0),
          },
          'gcEvents': [
            for (final event in gcEvents)
              {
                'kind': event.kind,
                'timestamp': event.timestamp,
                'gcType': event.json?['gcType'],
                'gcReason': event.json?['reason'],
              },
          ],
        });
      }
    }
    await output.parent.create(recursive: true);
    await output.writeAsString(
      const JsonEncoder.withIndent('  ').convert({
        'mode': 'dart-vm-jit',
        'sdk': Platform.version,
        'platform': Platform.operatingSystem,
        'trials': results,
      }),
    );
    stdout.writeln('Core VM samples saved to ${output.path}');
  } finally {
    await service.dispose();
  }
}

int _dynamic(int repetitions) {
  final first = state(1);
  final second = state(1);
  final branch = state(false);
  var observed = 0;
  late final ReactiveObserver observer;
  void read() {
    observed += observer.track(() => branch.value ? first.value : second.value);
  }

  observer = ReactiveObserver(read);
  read();
  for (var i = 0; i < repetitions; i++) {
    branch.value = !branch.value;
  }
  observer.dispose();
  if (observed != repetitions + 1) throw StateError('Lost dependency updates.');
  return observed;
}

int _immutable(int repetitions) {
  final stateCell = state((
    rows: List<int>.unmodifiable(List.filled(10000, 0)),
    selected: 0,
  ));
  var observed = 0;
  late final ReactiveObserver observer;
  observer = ReactiveObserver(() {
    observed = observer.track(() {
      final snapshot = stateCell.value;
      return snapshot.rows[snapshot.selected];
    });
  });
  observer.track(() => stateCell.value);

  for (var i = 0; i < repetitions; i++) {
    final index = i % 10000;
    stateCell.update((old) {
      final next = old.rows.toList();
      next[index] = i + 1;
      return (rows: List<int>.unmodifiable(next), selected: index);
    });
  }
  observer.dispose();
  if (observed != repetitions) throw StateError('Stale immutable snapshot.');
  return observed;
}

int _crossViewModel(int repetitions) {
  final source = _Source()..initialize();
  final dependent = _Dependent(source)..initialize();
  var hits = 0;
  late final ReactiveObserver observer;
  observer = ReactiveObserver(() {
    hits++;
    observer.track(() => dependent.value);
  });
  observer.track(() => dependent.value);
  for (var i = 0; i < repetitions; i++) {
    source.counter.value++;
  }
  observer.dispose();
  dependent.dispose();
  source.dispose();
  if (hits != repetitions) throw StateError('Lost cross-model updates.');
  return hits;
}

int _lifecycle(int repetitions) {
  var hits = 0;
  final observer = ReactiveObserver(() => hits++);
  for (var i = 0; i < repetitions; i++) {
    final model = _Source()..initialize();
    observer.track(() => model.counter.value);
    model.counter.value++;
    model.dispose();
    if (observer.dependencyCount != 0) throw StateError('Retained dependency.');
  }
  observer.dispose();
  if (hits != repetitions) throw StateError('Lost lifecycle updates.');
  return hits;
}

class _Source extends SimpleViewModel {
  final counter = state(0);

  @override
  void onInit() => own(counter);
}

class _Dependent extends SimpleViewModel {
  _Dependent(this.source);

  final _Source source;

  int get value => source.counter.value * 2;
}

int _sum(AllocationProfile profile, int? Function(ClassHeapStats) getCount) =>
    (profile.members ?? const <ClassHeapStats>[])
        .map((item) => getCount(item) ?? 0)
        .where((count) => count > 0)
        .fold(0, (total, count) => total + count);

List<(String, int, int)> _gcIntervals(
  Timeline timeline,
  int start,
  int end,
  String? isolateGroup,
) {
  final intervals = <(String, int, int)>[];
  final events = <(int, int, Map<String, dynamic>)>[];
  for (final event in timeline.traceEvents ?? const <TimelineEvent>[]) {
    final data = event.json;
    if (data case {'ts': final num timestamp, 'cat': 'GC'}) {
      final group = (data['args'] as Map?)?['isolateGroupId'];
      if (group != null && isolateGroup != null && group != isolateGroup) {
        continue;
      }
      events.add((timestamp.round(), events.length, data));
    }
  }
  events.sort((a, b) {
    final byTime = a.$1.compareTo(b.$1);
    return byTime == 0 ? a.$2.compareTo(b.$2) : byTime;
  });

  final open = <(Object?, Object?, String), List<int>>{};
  void add(String name, int first, int last) {
    final clippedStart = math.max(start, first);
    final clippedEnd = math.min(end, last);
    if (clippedStart < clippedEnd) {
      intervals.add((name, clippedStart, clippedEnd));
    }
  }

  for (final (timestamp, _, event) in events) {
    final name = event['name'] as String;
    final key = (event['pid'], event['tid'], name);
    switch (event['ph']) {
      case 'X':
        add(name, timestamp, timestamp + (event['dur'] as num).round());
      case 'B':
        (open[key] ??= []).add(timestamp);
      case 'E':
        final beginnings = open[key];
        if (beginnings != null && beginnings.isNotEmpty) {
          add(name, beginnings.removeLast(), timestamp);
        }
    }
  }
  return intervals..sort((a, b) => a.$2.compareTo(b.$2));
}

int _unionOf(List<(String, int, int)> intervals) {
  var covered = 0;
  var end = 0;
  for (final (_, start, stop) in intervals) {
    covered += math.max(0, stop - math.max(start, end));
    end = math.max(end, stop);
  }
  return covered;
}

Map<String, int?> _liveClasses(AllocationProfile profile) => {
  for (final item in profile.members ?? const <ClassHeapStats>[])
    if (_trackedClasses.contains(item.classRef?.name))
      item.classRef!.name!: item.instancesCurrent,
};
