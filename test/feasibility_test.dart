import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:simple_vm/simple_vm.dart';
import 'package:simple_vm/src/reactive/tracking.dart';

void main() {
  testWidgets('POC-01: a tracked read rebuilds once for several writes', (
    tester,
  ) async {
    final model = _Model()..initialize();
    addTearDown(model.dispose);
    var builds = 0;
    await tester.pumpWidget(
      _app(
        _BorrowedView(model, (context, vm) {
          builds++;
          return Text('${vm.count.value}');
        }),
      ),
    );

    model.count.value = 0;
    await tester.pump();
    expect(builds, 1);

    model.count.value = 1;
    model.count.value = 2;
    await tester.pump();
    expect(builds, 2);
    expect(find.text('2'), findsOneWidget);
  });

  testWidgets('POC-02: a write invalidates only subscribed components', (
    tester,
  ) async {
    final model = _Model()..initialize();
    addTearDown(model.dispose);
    var parentBuilds = 0;
    var leftBuilds = 0;
    var rightBuilds = 0;
    await tester.pumpWidget(
      _app(
        _BorrowedView(model, (_, _) {
          parentBuilds++;
          return Column(
            children: [
              _Reader((_, vm) {
                leftBuilds++;
                return Text('left ${vm.count.value}');
              }),
              _Reader((_, vm) {
                rightBuilds++;
                return Text('right ${vm.other.value}');
              }),
            ],
          );
        }),
      ),
    );

    model.count.value++;
    await tester.pump();
    expect((parentBuilds, leftBuilds, rightBuilds), (1, 2, 1));
  });

  testWidgets('POC-03: a getter tracks only the current branch', (
    tester,
  ) async {
    final model = _Model()..initialize();
    addTearDown(model.dispose);
    var builds = 0;
    await tester.pumpWidget(
      _app(
        _BorrowedView(model, (_, vm) {
          builds++;
          return Text('${vm.selected}');
        }),
      ),
    );

    model.useOther.value = true;
    await tester.pump();
    expect(find.text('10'), findsOneWidget);

    model.count.value++;
    await tester.pump();
    expect(builds, 2);

    model.other.value++;
    await tester.pump();
    expect(builds, 3);
    expect(find.text('11'), findsOneWidget);
  });

  test('POC-03: nested tracking restores its caller after an error', () {
    final before = state(0);
    final during = state(0);
    final after = state(0);
    var outerChanges = 0;
    var innerChanges = 0;
    final outer = ReactiveObserver(() => outerChanges++);
    final inner = ReactiveObserver(() => innerChanges++);
    addTearDown(outer.dispose);
    addTearDown(inner.dispose);

    outer.track(() {
      final first = before.value;
      expect(
        () => inner.track(() {
          throw StateError('failed at ${during.value}');
        }),
        throwsStateError,
      );
      return first + after.value;
    });
    expect(ReactiveObserver.isTracking, isFalse);
    during.value++;
    after.value++;
    expect((outerChanges, innerChanges), (1, 1));
  });

  testWidgets('POC-04: nested views and callbacks bind the correct instance', (
    tester,
  ) async {
    final session = _Model()..initialize();
    final outer = _Model(upstream: session)..initialize();
    final inner = _Model()..initialize();
    addTearDown(session.dispose);
    addTearDown(outer.dispose);
    addTearDown(inner.dispose);
    await tester.pumpWidget(
      _app(
        _BorrowedView(
          outer,
          (_, vm) => Column(
            children: [
              Text('session ${vm.upstreamCount}'),
              const _CountButton(key: ValueKey('outer')),
              _BorrowedView(
                inner,
                (_, _) => const _CountButton(key: ValueKey('inner')),
              ),
            ],
          ),
        ),
      ),
    );

    await tester.tap(find.byKey(const ValueKey('inner')));
    expect((outer.count.value, inner.count.value), (0, 1));
    await tester.tap(find.byKey(const ValueKey('outer')));
    session.count.value = 4;
    await tester.pump();
    expect((outer.count.value, inner.count.value), (1, 1));
    expect(find.text('session 4'), findsOneWidget);
  });

  testWidgets('POC-04: repeated reparenting binds the current ancestor', (
    tester,
  ) async {
    final left = _Model()..initialize();
    final right = _Model()..initialize();
    addTearDown(left.dispose);
    addTearDown(right.dispose);
    final key = GlobalKey();
    final button = _CountButton(key: key);

    Widget tree({required bool move}) => _app(
      Column(
        children: [
          _BorrowedView(left, (_, _) => move ? const SizedBox() : button),
          _BorrowedView(right, (_, _) => move ? button : const SizedBox()),
        ],
      ),
    );

    await tester.pumpWidget(tree(move: false));
    final element = key.currentContext;
    for (var move = 1; move <= 24; move++) {
      await tester.pumpWidget(tree(move: move.isOdd));
      expect(key.currentContext, same(element));
      await tester.tap(find.byKey(key));
      await tester.pump();
      expect(
        (left.count.value, right.count.value),
        (move ~/ 2, (move + 1) ~/ 2),
      );
    }
  });

  testWidgets('POC-05: unmount disposes only the owned model', (tester) async {
    final owned = _Model();
    final shared = _Model()..initialize();
    addTearDown(shared.dispose);
    await tester.pumpWidget(
      _app(
        Column(
          children: [
            _OwnedView(owned),
            _BorrowedView(shared, (_, vm) => Text('${vm.count.value}')),
          ],
        ),
      ),
    );
    final pending = Completer<int>();
    final finish = owned.load(pending.future);
    await tester.pumpWidget(const SizedBox());
    pending.complete(99);
    await finish;
    expect((owned.inits, owned.disposals, owned.cleanups), (1, 1, 1));
    expect(() => owned.count.value, throwsStateError);
    expect(() => owned.count.value = 3, throwsStateError);
    expect((shared.inits, shared.disposals, shared.cleanups), (1, 0, 0));
    shared.count.value = 1;
    await tester.pump();
    expect(tester.takeException(), isNull);
  });
}

Widget _app(Widget child) => Directionality(
  textDirection: TextDirection.ltr,
  child: Align(alignment: Alignment.topLeft, child: child),
);

class _Model extends SimpleViewModel {
  _Model({this.upstream});

  final _Model? upstream;
  final count = state(0);
  final other = state(10);
  final useOther = state(false);
  int inits = 0;
  int disposals = 0;
  int cleanups = 0;

  int get upstreamCount => upstream!.count.value;
  int get selected => useOther.value ? other.value : count.value;

  @override
  void onInit() {
    inits++;
    own(count);
    own(other);
    own(useOther);
    onCleanup(() => cleanups++);
  }

  @override
  void onDispose() => disposals++;

  Future<void> load(Future<int> pending) async {
    final result = await pending;
    if (isDisposed) return;
    count.value = result;
  }
}

class _BorrowedView extends SimpleView<_Model> {
  const _BorrowedView(super.model, this.render) : super.borrowed();

  final Widget Function(BuildContext, _Model) render;

  @override
  Widget build(BuildContext context, _Model vm) => render(context, vm);
}

class _OwnedView extends SimpleView<_Model> {
  const _OwnedView(this.model);

  final _Model model;

  @override
  _Model create() => model;

  @override
  Widget build(BuildContext context, _Model vm) => Text('${vm.count.value}');
}

class _Reader extends SimpleComponent<_Model> {
  const _Reader(this.render);

  final Widget Function(BuildContext, _Model) render;

  @override
  Widget build(BuildContext context, _Model vm) => render(context, vm);
}

class _CountButton extends SimpleComponent<_Model> {
  const _CountButton({super.key});

  @override
  Widget build(BuildContext context, _Model vm) => GestureDetector(
    behavior: HitTestBehavior.opaque,
    onTap: () => vm.count.value++,
    child: Text('increment ${vm.count.value}'),
  );
}
