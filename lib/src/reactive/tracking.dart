/// A subscription source independent of the value held by a state cell.
final class ReactiveNode {
  Set<ReactiveObserver>? _observers;
  bool _detached = false;
  int _version = 0;

  void read() => ReactiveObserver._activeReads?.add(this);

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

  // Tracking is synchronous, so only nested builds need a separate buffer.
  static final _outerReads = _TrackedReads();
  static _TrackedReads? _activeReads;
  static bool get isTracking => _activeReads != null;

  final void Function() onChange;
  final _dependencies = <ReactiveNode>{};

  int get dependencyCount => _dependencies.length;

  Iterable<String> get debugDependencies => _dependencies.map(
    (node) => '${identityHashCode(node).toRadixString(16)}@${node._version}',
  );

  T track<T>(T Function() build) {
    final previous = _activeReads;
    final reads = previous == null ? _outerReads : _TrackedReads();
    _activeReads = reads;
    var succeeded = false;
    try {
      final result = build();
      succeeded = true;
      return result;
    } finally {
      _activeReads = previous;
      try {
        // Keep recovery sources available after a failed build.
        if (succeeded) {
          _dependencies.removeWhere((node) {
            if (reads.contains(node)) return false;
            node.unsubscribe(this);
            return true;
          });
        }
        final first = reads.first;
        if (first != null) _subscribe(first);
        final second = reads.second;
        if (second != null) _subscribe(second);
        final overflow = reads.overflow;
        if (overflow != null) {
          for (final node in overflow) {
            _subscribe(node);
          }
        }
      } finally {
        reads.clear();
      }
    }
  }

  void _subscribe(ReactiveNode node) {
    if (!node._detached && _dependencies.add(node)) node.subscribe(this);
  }

  void dispose() {
    for (final node in _dependencies) {
      node.unsubscribe(this);
    }
    _dependencies.clear();
  }
}

/// Stores the first two distinct reads without allocating a hash table.
final class _TrackedReads {
  ReactiveNode? first;
  ReactiveNode? second;
  Set<ReactiveNode>? overflow;

  void add(ReactiveNode node) {
    if (identical(first, node) || identical(second, node)) return;
    if (first == null) {
      first = node;
    } else if (second == null) {
      second = node;
    } else {
      (overflow ??= <ReactiveNode>{}).add(node);
    }
  }

  bool contains(ReactiveNode node) =>
      identical(first, node) ||
      identical(second, node) ||
      (overflow?.contains(node) ?? false);

  void clear() {
    first = null;
    second = null;
    overflow = null;
  }
}
