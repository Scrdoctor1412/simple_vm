# Using SimpleVM

Start with the [Git dependency and runnable counter](../README.md#install-the-development-build)
in the README. The following examples use the development API.

## Choose the right type

| API | Use it to |
| --- | --- |
| `state(initialValue)` and `SimpleState<T>` | Store a value and observe reads made during a reactive build. |
| `SimpleViewModel` | Keep UI state, derived values, actions, and resource cleanup together. |
| `SimpleView<VM>` | Create and own a ViewModel for a widget subtree, or borrow an externally owned model. |
| `SimpleComponent<VM>` | Read the ancestor's model and give a smaller part of the UI its own reactive rebuild boundary. |

Import `package:simple_vm/simple_vm.dart` alongside Flutter's widget library.
Both `SimpleView` and `SimpleComponent` receive the model in
`build(BuildContext context, VM vm)`. Their widgets can call model methods
from event handlers.

## Read state in the widget that displays it

In the [counter](../README.md#quick-start), `CounterLabel` reads `vm.count`.
The getter reads the state cell during the label's build, so a change can
rebuild the label independently. The button only captures `vm.increment`,
which leaves the page's build unsubscribed to that cell.

Reads are tracked while a `SimpleView` or `SimpleComponent` is building,
including through synchronous getters. For a lazy list, read the collection
in the component's build and capture that snapshot in `itemBuilder`. A read
made only inside the later callback happens outside the component's tracking
window. Flutter can still rebuild widgets for reasons such as updated
inherited dependencies or parent configuration.

Use the exact same model type in the view and its components. For example,
`SimpleComponent<CounterModel>` resolves the nearest
`SimpleView<CounterModel>` above it.

## Update state in the model

Keep cells private and expose getters and action methods. Use `.value = next`
for a replacement or `update((current) => next)` when deriving a new value
from the current one. Call actions from event handlers or async completions.

SimpleVM compares the old and new values with Dart's `==`. For collections,
assign a new snapshot to make the change observable.

```dart
class TodoModel extends SimpleViewModel {
  final _items = state<List<String>>(const []);

  List<String> get items => _items.value;

  @override
  void onInit() => own(_items);

  void add(String title) {
    _items.update((items) => List.unmodifiable([...items, title]));
  }
}
```

`state(0)` infers `SimpleState<int>`. Supply a type argument when the initial
value needs guidance, such as `state<String?>(null)`.

## Decide who owns the model

| Setup | Initialize | Dispose |
| --- | --- | --- |
| `SimpleView.create()` returns a fresh model | SimpleVM initializes it when the view first builds. | SimpleVM disposes it when the view permanently unmounts. |
| `SimpleView.borrowed(model)` uses an existing model | The external owner initializes it before passing it to the view. | The external owner disposes it after all borrowing views have gone away. |

For example, to reuse the counter from the README, add this constructor to
`CounterPage`:

```dart
const CounterPage.borrowed(CounterModel model, {super.key})
  : super.borrowed(model);
```

Then replace `CounterPage()` in `main()` with `SharedCounterHost()`. Both
pages will read and update the same counter from their own components.

```dart
class SharedCounterHost extends StatefulWidget {
  const SharedCounterHost({super.key});

  @override
  State<SharedCounterHost> createState() => _SharedCounterHostState();
}

class _SharedCounterHostState extends State<SharedCounterHost> {
  late final CounterModel _model;

  @override
  void initState() {
    super.initState();
    _model = CounterModel()..initialize();
  }

  @override
  Widget build(BuildContext context) => Column(
    children: [
      Expanded(child: CounterPage.borrowed(_model)),
      Expanded(child: CounterPage.borrowed(_model)),
    ],
  );

  @override
  void dispose() {
    _model.dispose();
    super.dispose();
  }
}
```

Register a cell with `own(cell)` to tie it to the model's lifecycle. For
example, `own(_count)` in `onInit()` makes reads and writes fail after the
counter's model disposes. Register resources with `onCleanup`, such as
`onCleanup(timer.cancel)` for a Dart timer. For a resource with asynchronous
cancellation, handle cancellation errors at the resource boundary.

Inject dependencies into the model constructor. Pass a service or shared
model when calling `create()`, then keep that dependency scoped to the
request, screen, or session that owns it.

## Handle asynchronous results

An in-flight request can finish after a screen closes or after a newer
request. Check `isDisposed` before committing the result. If the latest
request should win, track a request ID as well.

```dart
class RemoteCountModel extends SimpleViewModel {
  final _count = state(0);
  int _requestId = 0;

  int get count => _count.value;

  @override
  void onInit() => own(_count);

  Future<void> refresh(Future<int> Function() load) async {
    final requestId = ++_requestId;
    final result = await load();
    if (isDisposed || requestId != _requestId) return;
    _count.value = result;
  }
}
```

This example leaves error handling to the caller. The request ID controls
which response may update the UI. Use the underlying API's cancellation
mechanism when you also need to stop work.

## Test a ViewModel

For a model test, the test itself owns the instance. Initialize it, exercise
the actions, and register disposal with the test framework.

```dart
test('increments the counter', () {
  final vm = CounterModel()..initialize();
  addTearDown(vm.dispose);

  vm.increment();

  expect(vm.count, 1);
});
```

Use `package:flutter_test/flutter_test.dart` for `test`, `addTearDown`, and
`expect`. For widget tests, pump the owning view and use `tester.pump()`
after input to check the updated UI.

## Troubleshooting

| Symptom | Check |
| --- | --- |
| `No ancestor SimpleView` | Place the component under a view with the same model type parameter. |
| A list change does not appear | Replace the collection snapshot and read it during a reactive build. |
| A state write fails during build | Move the write to an input callback, async completion, or the model's initialization. |
| A borrowed model is rejected | Call `initialize()` before mounting its borrowers and keep the owner alive while they are mounted. |
| A state cell has been disposed | Check ownership and guard late async results with `isDisposed`. |

See the [API specification](specification.md) for exact lifecycle and
tracking semantics, and the [example workflows](use-cases.md) for dashboard,
checkout, and chat scenarios.
