import 'state.dart';

enum _Phase { created, initializing, active, disposing, disposed }

/// Owns presentation state and resources for a screen, feature, or session.
abstract class SimpleViewModel {
  _Phase _phase = _Phase.created;
  final _cells = <SimpleState<Object?>>{};
  final _cleanup = <void Function()>[];

  /// Whether teardown has begun. Useful after awaiting an asynchronous result.
  bool get isDisposed =>
      _phase == _Phase.disposing || _phase == _Phase.disposed;

  /// Initializes a model created by a caller outside a view.
  ///
  /// A view initializes models that it creates. Shared owners call this before
  /// passing the model to a borrowed view.
  void initialize() {
    if (_phase == _Phase.active) return;
    if (_phase != _Phase.created) {
      throw StateError('Cannot initialize a view model in phase $_phase.');
    }

    _phase = _Phase.initializing;
    try {
      onInit();
      _phase = _Phase.active;
    } catch (error, stack) {
      _release(error, stack);
    }
  }

  /// Called once at initialization. Register owned cells and resources here.
  void onInit() {}

  /// Called once during teardown, before registered resources are released.
  void onDispose() {}

  /// Registers a state cell that is exclusive to this model.
  SimpleState<T> own<T>(SimpleState<T> cell) {
    _checkRegistration();
    claimState(cell, _cells);
    return cell;
  }

  /// Releases a resource when this model is disposed, in reverse order.
  void onCleanup(void Function() release) {
    _checkRegistration();
    _cleanup.add(release);
  }

  /// Disposes a model owned by this caller.
  void dispose() {
    if (isDisposed) return;
    if (_phase == _Phase.initializing) {
      throw StateError('Cannot dispose a view model during initialization.');
    }
    _release();
  }

  void _checkRegistration() {
    if (isDisposed) {
      throw StateError('Cannot register resources on a disposed view model.');
    }
  }

  void _release([Object? initialError, StackTrace? initialStack]) {
    _phase = _Phase.disposing;
    var error = initialError;
    var stack = initialStack;
    final secondary = <(Object, StackTrace)>[];

    void release(void Function() action) {
      try {
        action();
      } catch (failure, trace) {
        if (error == null) {
          error = failure;
          stack = trace;
        } else {
          secondary.add((failure, trace));
        }
      }
    }

    release(onDispose);
    for (final action in _cleanup.reversed) {
      release(action);
    }
    for (final cell in _cells) {
      disposeState(cell);
    }
    _cleanup.clear();
    _cells.clear();
    _phase = _Phase.disposed;

    final first = error;
    if (first == null) return;
    if (secondary.isNotEmpty) {
      Error.throwWithStackTrace(_LifecycleFailure(first, secondary), stack!);
    }
    Error.throwWithStackTrace(first, stack!);
  }
}

void checkActive(SimpleViewModel model) {
  if (model._phase != _Phase.active) {
    throw StateError('A borrowed view model must be initialized and active.');
  }
}

void initializeOwned(SimpleViewModel model) {
  if (model._phase != _Phase.created) {
    throw StateError('An owned view must create a fresh view model.');
  }
  model.initialize();
}

final class _LifecycleFailure implements Exception {
  const _LifecycleFailure(this.first, this.secondary);

  final Object first;
  final List<(Object, StackTrace)> secondary;

  @override
  String toString() => [
    'SimpleViewModel lifecycle failed: $first',
    for (final (error, stack) in secondary) '$error\n$stack',
  ].join('\n');
}
