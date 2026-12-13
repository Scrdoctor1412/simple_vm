import 'dart:async';
import 'dart:math';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:simple_vm/simple_vm.dart';
import 'package:simple_vm/src/reactive/tracking.dart';

void main() {
  test('nullable, record, collection, and sealed snapshots', () {
    final SimpleState<int?> nullable = state(null);
    final coordinates = state((x: 1, y: 2));
    final list = state<List<int>>([1]);
    final status = state<_Status>(const _Idle());
    var invalidations = 0;
    final observer = ReactiveObserver(() => invalidations++);
    observer.track(
      () => (nullable.value, coordinates.value, list.value, status.value),
    );

    nullable.value = null;
    coordinates.value = (x: 1, y: 2);
    list.value.add(2);
    expect(invalidations, 0);

    nullable.value = 1;
    coordinates.value = (x: 2, y: 1);
    list.update((previous) => [...previous, 3]);
    status.value = const _Done('paid');
    expect(invalidations, 4);
    expect(list.value, [1, 2, 3]);
    expect(switch (status.value) {
      _Idle() => null,
      _Done(:final receipt) => receipt,
    }, 'paid');
    observer.dispose();
  });

  test('reentrant and build-phase writes fail without committing', () {
    final cell = state(1);
    final observer = ReactiveObserver(() {});

    expect(
      () => cell.update((value) {
        cell.value = 2;
        return value + 1;
      }),
      throwsStateError,
    );
    expect(() => observer.track(() => cell.value = 3), throwsStateError);
    expect(cell.value, 1);
    expect(
      () => cell.update((_) => throw FormatException()),
      throwsFormatException,
    );
    expect(cell.value, 1);
    cell.update((value) => value + 1);
    expect(cell.value, 2);
  });

  test('cleanup is exhaustive, ordered, exclusive, and idempotent', () {
    final model = _Counter()..initialize();
    final other = _Counter()..initialize();
    final log = <int>[];
    model.onCleanup(() => log.add(1));
    model.onCleanup(() {
      log.add(2);
      throw FormatException('cleanup failed');
    });
    model.onCleanup(() => log.add(3));
    expect(() => other.own(model.count), throwsStateError);
    expect(model.dispose, throwsFormatException);
    expect(log, [3, 2, 1]);
    expect(model.dispose, returnsNormally);
    expect(model.isDisposed, isTrue);
    expect(() => model.count.value, throwsStateError);
    other.dispose();
  });

  test('failed initialization still releases owned resources', () {
    final model = _FailsInit();
    expect(model.initialize, throwsFormatException);
    expect(model.isDisposed, isTrue);
    expect(model.released, isTrue);
    expect(() => model.cell.value, throwsStateError);
    expect(model.initialize, throwsStateError);
  });

  test('seeded dynamic graph matches an independent subscription model', () {
    final random = Random(15583);
    final cells = List.generate(128, (_) => state(0));
    final notified = <int>{};
    final observers = List.generate(
      64,
      (id) => ReactiveObserver(() => notified.add(id)),
    );
    final expected = List.generate(observers.length, (_) => <int>{});
    for (var step = 0; step < 10000; step++) {
      if (random.nextBool()) {
        final id = random.nextInt(observers.length);
        final reads = {
          for (var i = 0; i < 8; i++) random.nextInt(cells.length),
        };
        observers[id].track(() => [for (final i in reads) cells[i].value]);
        expected[id] = reads;
      } else {
        final id = random.nextInt(cells.length);
        notified.clear();
        cells[id].value++;
        expect(notified, {
          for (var i = 0; i < expected.length; i++)
            if (expected[i].contains(id)) i,
        });
      }
    }
    for (final observer in observers) {
      observer.dispose();
      expect(observer.dependencyCount, 0);
    }
    notified.clear();
    for (final cell in cells) {
      cell.value++;
    }
    expect(notified, isEmpty);
  });

  test('disposed cells detach from retained observers', () {
    final observer = ReactiveObserver(() {});
    for (var i = 0; i < 1000; i++) {
      final model = _Counter()..initialize();
      observer.track(() => model.count.value);
      expect(observer.dependencyCount, 1);
      model.dispose();
      expect(observer.dependencyCount, 0);
    }
  });

  test('repeated failed tracking recovers and drops obsolete edges', () {
    final active = state(0);
    final abandoned = List.generate(64, (_) => state(0));
    var notifications = 0;
    final observer = ReactiveObserver(() => notifications++);
    addTearDown(observer.dispose);

    for (var cycle = 0; cycle < 32; cycle++) {
      observer.track(() => active.value);
      for (final cell in abandoned) {
        expect(
          () =>
              observer.track(() => throw StateError('build at ${cell.value}')),
          throwsStateError,
        );
        expect(ReactiveObserver.isTracking, isFalse);
      }
      expect(observer.dependencyCount, abandoned.length + 1);
      observer.track(() => active.value);
      expect(observer.dependencyCount, 1);

      final before = notifications;
      for (final cell in abandoned) {
        cell.value++;
      }
      expect(notifications, before);
      active.value++;
      expect(notifications, before + 1);
    }
  });

  test('tracking isolates repeated and nested reads across builds', () {
    final first = state(0);
    final second = state(0);
    final third = state(0);
    final nested = state(0);
    var outerChanges = 0;
    var innerChanges = 0;
    final outer = ReactiveObserver(() => outerChanges++);
    final inner = ReactiveObserver(() => innerChanges++);
    addTearDown(outer.dispose);
    addTearDown(inner.dispose);

    expect(
      outer.track(() {
        final sum = first.value + second.value + first.value;
        inner.track(() => nested.value + nested.value);
        return sum + third.value + third.value;
      }),
      0,
    );
    expect((outer.dependencyCount, inner.dependencyCount), (3, 1));
    expect(ReactiveObserver.isTracking, isFalse);

    third.value++;
    nested.value++;
    expect((outerChanges, innerChanges), (1, 1));

    outer.track(() => second.value + second.value);
    inner.track(() => first.value);
    expect((outer.dependencyCount, inner.dependencyCount), (1, 1));
    third.value++;
    nested.value++;
    expect((outerChanges, innerChanges), (1, 1));

    first.value++;
    second.value++;
    expect((outerChanges, innerChanges), (2, 2));
  });

  testWidgets('changing an owned view key starts a new lifecycle', (
    tester,
  ) async {
    final models = <_Counter>[];
    Widget tree(Key key) => Directionality(
      textDirection: TextDirection.ltr,
      child: _CounterView(() {
        final model = _Counter();
        models.add(model);
        return model;
      }, key: key),
    );

    await tester.pumpWidget(tree(const ValueKey(1)));
    await tester.pumpWidget(tree(const ValueKey(1)));
    expect(models.length, 1);
    await tester.pumpWidget(tree(const ValueKey(2)));
    expect(models.length, 2);
    expect(models.first.isDisposed, isTrue);
    expect(models.last.isDisposed, isFalse);
    await tester.pumpWidget(const SizedBox());
    expect(models.last.isDisposed, isTrue);
  });

  testWidgets('a write during a regular Flutter build defers invalidation', (
    tester,
  ) async {
    final model = _Counter()..initialize();
    addTearDown(model.dispose);
    final view = _BorrowedCounter(model);
    Widget tree({required bool write}) => Directionality(
      textDirection: TextDirection.ltr,
      child: Column(
        children: [
          view,
          Builder(
            builder: (_) {
              if (write) model.count.value = 5;
              return const SizedBox();
            },
          ),
        ],
      ),
    );
    await tester.pumpWidget(tree(write: false));
    await tester.pumpWidget(tree(write: true));
    expect(tester.takeException(), isNull);
    await tester.pump();
    expect(find.text('5'), findsOneWidget);
  });

  testWidgets(
    'queued invalidation survives repeated unmount in the same frame',
    (tester) async {
      final model = _Counter()..initialize();
      addTearDown(model.dispose);
      var builds = 0;
      final view = _CountingCounter(model, () => builds++);

      Widget tree({required bool remove}) => Directionality(
        textDirection: TextDirection.ltr,
        child: Column(
          children: [
            Builder(
              builder: (_) {
                if (remove) model.count.value++;
                return const SizedBox();
              },
            ),
            if (!remove) view,
          ],
        ),
      );

      for (var cycle = 1; cycle <= 64; cycle++) {
        await tester.pumpWidget(tree(remove: false));
        await tester.pumpWidget(tree(remove: true));
        model.count.value++;
        await tester.pump();
        expect(builds, cycle);
        expect(tester.takeException(), isNull);
      }
    },
  );

  testWidgets('Navigator coverage keeps the route owner alive', (tester) async {
    final navigator = GlobalKey<NavigatorState>();
    final model = _Counter();
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Navigator(
          key: navigator,
          onGenerateRoute: (_) => _route(_CounterView(() => model)),
        ),
      ),
    );
    unawaited(navigator.currentState!.push<void>(_route(const SizedBox())));
    await tester.pumpAndSettle();
    expect(model.isDisposed, isFalse);
    model.count.value = 12;
    navigator.currentState!.pop();
    await tester.pumpAndSettle();
    expect(find.text('12'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    expect(model.isDisposed, isTrue);
  });

  testWidgets('a failed build recovers on a subscribed state change', (
    tester,
  ) async {
    final model = _Counter()..initialize();
    addTearDown(model.dispose);
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: _RecoveringCounter(model),
      ),
    );
    expect(tester.takeException(), isStateError);
    model.count.value = 2;
    await tester.pump();
    expect(find.text('2'), findsOneWidget);
  });

  testWidgets('reassemble and GlobalKey move keep the owned model', (
    tester,
  ) async {
    final key = GlobalKey();
    final model = _Counter();
    var creates = 0;
    final view = _CounterView(() {
      creates++;
      return model;
    }, key: key);

    Widget tree({required bool move}) => Directionality(
      textDirection: TextDirection.ltr,
      child: Row(
        children: [
          SizedBox(key: const ValueKey('left'), child: move ? null : view),
          SizedBox(key: const ValueKey('right'), child: move ? view : null),
        ],
      ),
    );

    await tester.pumpWidget(tree(move: false));
    final element = key.currentContext;
    final reassembly = tester.binding.reassembleApplication();
    await tester.pumpAndSettle();
    await reassembly;
    await tester.pumpWidget(tree(move: true));
    expect(key.currentContext, same(element));
    model.count.value = 42;
    await tester.pump();
    expect(find.text('42'), findsOneWidget);
    expect(creates, 1);
    expect(model.isDisposed, isFalse);
    await tester.pumpWidget(const SizedBox());
    expect(model.isDisposed, isTrue);
  });
}

Route<void> _route(Widget child) =>
    PageRouteBuilder<void>(pageBuilder: (_, _, _) => child);

sealed class _Status {
  const _Status();
}

final class _Idle extends _Status {
  const _Idle();
}

final class _Done extends _Status {
  const _Done(this.receipt);

  final String receipt;
}

class _Counter extends SimpleViewModel {
  final count = state(0);

  @override
  void onInit() => own(count);
}

class _FailsInit extends SimpleViewModel {
  final cell = state(0);
  bool released = false;

  @override
  void onInit() {
    own(cell);
    onCleanup(() => released = true);
    throw FormatException('init failed');
  }
}

class _CounterView extends SimpleView<_Counter> {
  const _CounterView(this.factory, {super.key});

  final _Counter Function() factory;

  @override
  _Counter create() => factory();

  @override
  Widget build(BuildContext context, _Counter vm) => Text('${vm.count.value}');
}

class _BorrowedCounter extends SimpleView<_Counter> {
  const _BorrowedCounter(super.model) : super.borrowed();

  @override
  Widget build(BuildContext context, _Counter vm) => Text('${vm.count.value}');
}

class _CountingCounter extends SimpleView<_Counter> {
  const _CountingCounter(super.model, this.onBuild) : super.borrowed();

  final VoidCallback onBuild;

  @override
  Widget build(BuildContext context, _Counter vm) {
    onBuild();
    return Text('${vm.count.value}');
  }
}

class _RecoveringCounter extends SimpleView<_Counter> {
  const _RecoveringCounter(super.model) : super.borrowed();

  @override
  Widget build(BuildContext context, _Counter vm) {
    final value = vm.count.value;
    if (value == 0) throw StateError('Waiting for a value');
    return Text('$value');
  }
}
