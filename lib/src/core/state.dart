import '../reactive/tracking.dart';

/// Creates a reactive cell holding an initial snapshot.
SimpleState<T> state<T>(T initialValue) => SimpleState<T>._(initialValue);

/// A reactive snapshot. Assign a new value to propagate a change.
final class SimpleState<T> {
  SimpleState._(this._value);

  final _node = ReactiveNode();
  T _value;
  bool _disposed = false;
  bool _owned = false;
  bool _writing = false;

  /// Reads this value and tracks it when called by a reactive build.
  T get value {
    _checkAlive();
    _node.read();
    return _value;
  }

  set value(T next) {
    _beginWrite();
    _commit(next);
  }

  /// Replaces the current snapshot with the result of a synchronous transform.
  void update(T Function(T current) transform) {
    _beginWrite();
    final T next;
    try {
      next = transform(_value);
    } catch (_) {
      _writing = false;
      rethrow;
    }
    _commit(next);
  }

  void _beginWrite() {
    _checkAlive();
    if (ReactiveObserver.isTracking) {
      throw StateError('Cannot write state during a reactive build.');
    }
    if (_writing) {
      throw StateError('Cannot write a state cell from its own update.');
    }

    _writing = true;
  }

  void _commit(T next) {
    try {
      _checkAlive();
      final unchanged = _value == next;
      _checkAlive();
      if (unchanged) return;
      _value = next;
    } finally {
      _writing = false;
    }
    _node.changed();
  }

  void _checkAlive() {
    if (_disposed) throw StateError('This state cell has been disposed.');
  }

  void _dispose() {
    _disposed = true;
    _node.detach();
  }
}

void claimState(SimpleState<Object?> cell, Set<SimpleState<Object?>> owned) {
  cell._checkAlive();
  if (owned.contains(cell)) return;
  if (cell._owned) throw StateError('This state cell already has an owner.');
  cell._owned = true;
  owned.add(cell);
}

void disposeState(SimpleState<Object?> cell) => cell._dispose();
