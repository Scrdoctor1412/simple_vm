# SimpleVM specification

The development SDK baseline is Flutter 3.50.3 with Dart 3.14.3.
Start with the [usage guide](usage.md) to build and share a view model.

## Public API

- `state(initial)` creates a `SimpleState<T>` cell with a mutable `value` and a
  synchronous `update` transform. The cell compares snapshots with Dart's
  `==`. Collections follow their own equality semantics. Assign a fresh
  snapshot when updating ordinary lists or maps.
- `SimpleViewModel` owns presentation logic and optionally registers individual cells
  with `own` and cleanup callbacks with `onCleanup`.
- `SimpleView<VM>` creates an element-owned model through `create()` or accepts a
  caller-owned active model through `SimpleView.borrowed`.
- `SimpleComponent<VM>` obtains the nearest ancestor `SimpleView<VM>` using
  the same exact generic type. Each component has its own dependencies.

Import `package:simple_vm/simple_vm.dart` alongside Flutter's widget library
to use both sets of types in the same file.

## Reads, writes, and rebuilds

A reactive build observes synchronous reads from any state instance, including
reads in Dart getters and in injected models. A successful build replaces the
previous dependency set. A failed build keeps existing subscriptions and adds
reads made before the exception, so a recovering write can trigger a retry.
Nested observers restore the outer observer even when an inner build fails.

Reads outside this synchronous window retrieve the value without subscribing.
The reactive boundary is the view or component, and framework-driven rebuilds
also apply. Dart getters are evaluated each time they are called.
Read list snapshots in the component build before passing them to a
`ListView.builder` callback, or give individual rows their own component.

Writes during a reactive build and writes to the same cell from inside an
ongoing transform or equality comparison throw `StateError`. A failed
transform leaves its target cell unchanged. Writes across cells are individual
operations. Flutter coalesces dirty elements. Writes originating in another
widget during a persistent frame callback schedule invalidation after that
frame. Other writes request a rebuild immediately through Flutter scheduling.

## Binding and ownership decision

`build(BuildContext context, VM vm)` is the binding contract. Flutter widgets
are configuration objects and a single const widget can be inflated by
multiple elements. An element owns the actual binding. A getter based on the
currently building element would lose this information when an event callback
runs later. The explicit parameter lets a closure capture the correct model.
The feasibility suite exercises nested same-type models, out-of-build event
callbacks, and GlobalKey moves between model scopes.

See Flutter's [Element lifecycle](https://api.flutter.dev/flutter/widgets/Element-class.html)
and [dirty-element scheduling](https://api.flutter.dev/flutter/widgets/Element/markNeedsBuild.html).

Each owned view creates a fresh model and initializes it on first build. The
model survives widget updates with the same identity and route coverage.
Permanent unmount releases the model. Changing the view key creates a new
lifecycle. A borrowed model is initialized and disposed by its external owner.
Constructor injection is the way to connect independent model instances.

Register a cell once with its exclusive owner. An unowned cell follows normal
Dart reachability rules. Shared state belongs to the shared owner. A disposed
cell rejects reads and writes, including stale async updates. Teardown calls
`onDispose` once, releases cleanup callbacks in reverse registration order, and
detaches owned cells. Teardown continues if callbacks throw, and propagates
the errors with stack information. Use synchronous cleanup to detach Dart
resources and handle any asynchronous cancellation errors at their source.

## Asynchronous work

Keep ordinary futures, streams, and isolate work in Dart. After an await,
check `isDisposed` before committing a value. Use a request ID or cancel the
previous subscription for latest-wins behavior. A request ID prevents stale
commits. Cancellation requires support from the source. Log or surface failed
requests with their stack trace. Examples cover both request and stream usage.
