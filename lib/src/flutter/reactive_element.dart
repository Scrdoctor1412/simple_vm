import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

import '../reactive/tracking.dart';

abstract class ReactiveElement extends ComponentElement {
  ReactiveElement(super.widget);

  late final _observer = ReactiveObserver(_invalidate);
  bool _queued = false;
  int _builds = 0;

  Widget track(Widget Function() build) {
    assert(() {
      _builds++;
      return true;
    }());
    return _observer.track(build);
  }

  void _invalidate() {
    final scheduler = SchedulerBinding.instance;
    if (scheduler.schedulerPhase != SchedulerPhase.persistentCallbacks) {
      markNeedsBuild();
      return;
    }
    if (_queued) return;
    _queued = true;
    scheduler.addPostFrameCallback((_) {
      _queued = false;
      if (mounted) markNeedsBuild();
    });
  }

  @override
  void update(covariant Widget newWidget) {
    super.update(newWidget);
    rebuild(force: true);
  }

  @override
  void unmount() {
    _observer.dispose();
    super.unmount();
  }

  @override
  void debugFillProperties(DiagnosticPropertiesBuilder properties) {
    super.debugFillProperties(properties);
    properties.add(IntProperty('simple_vm builds', _builds));
    properties.add(
      IntProperty('simple_vm dependencies', _observer.dependencyCount),
    );
    properties.add(
      IterableProperty(
        'simple_vm dependency revisions',
        _observer.debugDependencies,
      ),
    );
  }
}
