/// A subscription source independent of the value held by a state cell.
final class ReactiveNode {
  Set<ReactiveObserver>? _observers;
  bool _detached = false;
  int _version = 0;

  void read() => ReactiveObserver._current?._reads?.add(this);

  void subscribe(ReactiveObserver observer) =>
      (_observers ??= <ReactiveObserver>{}).add(observer);

  void unsubscribe(ReactiveObserver observer) => _observers?.remove(observer);

  void changed() {
    _version++;
    final observers = _observers;
    if (observers == null || observers.isEmpty) return;
    if (observers.length == 1) {
      observers.first.onChange();
      return;
    }
    for (final observer in observers.toList(growable: false)) {
      observer.onChange();
    }
  }

  void detach() {
    _detached = true;
    final observers = _observers;
    _observers = null;
    if (observers == null) return;
    for (final observer in observers) {
      observer._dependencies.remove(this);
    }
  }
}

final class ReactiveObserver {
  ReactiveObserver(this.onChange);

  static ReactiveObserver? _current;
  static bool get isTracking => _current != null;

  final void Function() onChange;
  final _dependencies = <ReactiveNode>{};
  Set<ReactiveNode>? _reads;

  int get dependencyCount => _dependencies.length;

  Iterable<String> get debugDependencies => _dependencies.map(
    (node) => '${identityHashCode(node).toRadixString(16)}@${node._version}',
  );

  T track<T>(T Function() build) {
    final previous = _current;
    final reads = <ReactiveNode>{};
    _current = this;
    _reads = reads;
    var succeeded = false;
    try {
      final result = build();
      succeeded = true;
      return result;
    } finally {
      _current = previous;
      _reads = null;
      // Keep recovery sources available after a failed build.
      if (succeeded) {
        _dependencies.removeWhere((node) {
          if (reads.contains(node)) return false;
          node.unsubscribe(this);
          return true;
        });
      }
      for (final node in reads) {
        if (!node._detached && _dependencies.add(node)) {
          node.subscribe(this);
        }
      }
    }
  }

  void dispose() {
    for (final node in _dependencies) {
      node.unsubscribe(this);
    }
    _dependencies.clear();
  }
}
