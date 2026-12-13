import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart' as bloc;
import 'package:flutter_riverpod/flutter_riverpod.dart' as riverpod;
import 'package:get/get.dart' as getx;
import 'package:provider/provider.dart' as provider;
import 'package:signals_flutter/signals_flutter.dart' as signals;
import 'package:simple_vm/simple_vm.dart';

typedef RenderValue = Widget Function(int);
typedef Observe = Widget Function(int, RenderValue);
typedef ObserveBranch = Widget Function(
  int gate,
  int first,
  int second,
  RenderValue,
);

enum Library {
  simpleVm,
  setState,
  valueNotifier,
  changeNotifier,
  provider,
  getx,
  riverpod,
  cubit,
  signals,
}

class Adapter {
  const Adapter({
    required this.write,
    required this.observe,
    this.observeBranch,
    this.wrap = _identity,
    this.dispose = _doNothing,
  });

  final void Function(int, int) write;
  final Observe observe;
  final ObserveBranch? observeBranch;
  final Widget Function(Widget) wrap;
  final FutureOr<void> Function() dispose;
}

Widget _identity(Widget widget) => widget;
void _doNothing() {}

Adapter createAdapter(Library library, int size) => switch (library) {
  Library.simpleVm => _simpleVm(size),
  Library.setState => _setState(size),
  Library.valueNotifier => _valueNotifier(size),
  Library.changeNotifier => _notifier(size, useProvider: false),
  Library.provider => _notifier(size, useProvider: true),
  Library.getx => _getx(size),
  Library.riverpod => _riverpod(size),
  Library.cubit => _cubit(size),
  Library.signals => _signals(size),
};

Adapter _simpleVm(int size) {
  final model = _GridModel(size)..initialize();
  return Adapter(
    write: (index, value) => model.cells[index].value = value,
    observe: _Cell.new,
    observeBranch: _BranchCell.new,
    wrap: (child) => _Grid(model, child),
    dispose: model.dispose,
  );
}

class _GridModel extends SimpleViewModel {
  _GridModel(int size) : cells = List.generate(size, (_) => state(0));

  final List<SimpleState<int>> cells;

  @override
  void onInit() {
    for (final cell in cells) {
      own(cell);
    }
  }
}

class _Grid extends SimpleView<_GridModel> {
  const _Grid(super.model, this.child) : super.borrowed();

  final Widget child;

  @override
  Widget build(BuildContext context, _GridModel vm) => child;
}

class _Cell extends SimpleComponent<_GridModel> {
  const _Cell(this.index, this.render);

  final int index;
  final RenderValue render;

  @override
  Widget build(BuildContext context, _GridModel vm) =>
      render(vm.cells[index].value);
}

class _BranchCell extends SimpleComponent<_GridModel> {
  const _BranchCell(this.gate, this.first, this.second, this.render);

  final int gate;
  final int first;
  final int second;
  final RenderValue render;

  @override
  Widget build(BuildContext context, _GridModel vm) {
    final index = vm.cells[gate].value.isEven ? first : second;
    return render(vm.cells[index].value);
  }
}

Adapter _setState(int size) {
  final cells = List.generate(size, (_) => _SetStateCell());
  return Adapter(
    write: (index, value) => cells[index].write(value),
    observe: (index, render) => _SetStateObserver(cells[index], render),
  );
}

class _SetStateCell {
  int value = 0;
  final listeners = <VoidCallback>{};

  void write(int next) {
    if (value == next) return;
    value = next;
    for (final listener in listeners) {
      listener();
    }
  }
}

class _SetStateObserver extends StatefulWidget {
  const _SetStateObserver(this.cell, this.render);

  final _SetStateCell cell;
  final RenderValue render;

  @override
  State<_SetStateObserver> createState() => _SetStateObserverState();
}

class _SetStateObserverState extends State<_SetStateObserver> {
  void _change() => setState(() {});

  @override
  void initState() {
    super.initState();
    widget.cell.listeners.add(_change);
  }

  @override
  void didUpdateWidget(_SetStateObserver oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (identical(oldWidget.cell, widget.cell)) return;
    oldWidget.cell.listeners.remove(_change);
    widget.cell.listeners.add(_change);
  }

  @override
  void dispose() {
    widget.cell.listeners.remove(_change);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.render(widget.cell.value);
}

Adapter _valueNotifier(int size) {
  final cells = List.generate(size, (_) => ValueNotifier(0));
  return Adapter(
    write: (index, value) => cells[index].value = value,
    observe: (index, render) => ValueListenableBuilder(
      valueListenable: cells[index],
      builder: (_, value, _) => render(value),
    ),
    dispose: () {
      for (final cell in cells) {
        cell.dispose();
      }
    },
  );
}

class _Notifier extends ChangeNotifier {
  int value = 0;

  void write(int next) {
    if (value == next) return;
    value = next;
    notifyListeners();
  }
}

Adapter _notifier(int size, {required bool useProvider}) {
  final cells = List.generate(size, (_) => _Notifier());
  return Adapter(
    write: (index, value) => cells[index].write(value),
    observe: (index, render) {
      final cell = cells[index];
      return useProvider
          ? provider.ChangeNotifierProvider.value(
              value: cell,
              child: provider.Consumer<_Notifier>(
                builder: (_, notifier, _) => render(notifier.value),
              ),
            )
          : ListenableBuilder(
              listenable: cell,
              builder: (_, _) => render(cell.value),
            );
    },
    dispose: () {
      for (final cell in cells) {
        cell.dispose();
      }
    },
  );
}

Adapter _getx(int size) {
  final cells = List.generate(size, (_) => getx.RxInt(0));
  return Adapter(
    write: (index, value) => cells[index].value = value,
    observe: (index, render) => getx.Obx(() => render(cells[index].value)),
    dispose: () {
      for (final cell in cells) {
        cell.close();
      }
    },
  );
}

class _RiverpodCell extends riverpod.Notifier<int> {
  @override
  int build() => 0;

  void write(int value) => this.state = value;
}

Adapter _riverpod(int size) {
  final container = riverpod.ProviderContainer();
  final cells = List.generate(
    size,
    (_) => riverpod.NotifierProvider<_RiverpodCell, int>(_RiverpodCell.new),
  );
  final notifiers = [for (final cell in cells) container.read(cell.notifier)];
  return Adapter(
    write: (index, value) => notifiers[index].write(value),
    observe: (index, render) => riverpod.Consumer(
      builder: (_, ref, _) => render(ref.watch(cells[index])),
    ),
    wrap: (child) =>
        riverpod.UncontrolledProviderScope(container: container, child: child),
    dispose: container.dispose,
  );
}

class _Cubit extends bloc.Cubit<int> {
  _Cubit() : super(0);

  void write(int value) => emit(value);
}

Adapter _cubit(int size) {
  final cells = List.generate(size, (_) => _Cubit());
  return Adapter(
    write: (index, value) => cells[index].write(value),
    observe: (index, render) => bloc.BlocBuilder<_Cubit, int>(
      bloc: cells[index],
      builder: (_, value) => render(value),
    ),
    dispose: () async {
      await Future.wait([for (final cell in cells) cell.close()]);
    },
  );
}

Adapter _signals(int size) {
  final cells = List.generate(size, (_) => signals.signal(0));
  return Adapter(
    write: (index, value) => cells[index].value = value,
    observe: (index, render) =>
        signals.SignalBuilder(builder: (_) => render(cells[index].value)),
    dispose: () {
      for (final cell in cells) {
        cell.dispose();
      }
    },
  );
}
