import 'package:flutter/widgets.dart';

import '../core/view_model.dart';
import 'reactive_element.dart';
import 'view.dart';

/// Reactively builds with the nearest ancestor view of the same model type.
abstract class Component<VM extends ViewModel> extends Widget {
  const Component({super.key});

  @protected
  Widget build(BuildContext context, VM vm);

  @override
  ComponentElement createElement() => _ComponentElement<VM>(this);
}

final class _ComponentElement<VM extends ViewModel> extends ReactiveElement {
  _ComponentElement(Component<VM> super.widget);

  @override
  Widget build() {
    final component = widget as Component<VM>;
    final scope = dependOnInheritedWidgetOfExactType<ViewModelScope<VM>>();
    if (scope == null) {
      throw FlutterError(
        'No ancestor View<$VM> found for ${component.runtimeType}.',
      );
    }
    checkActive(scope.model);
    return track(() => component.build(this, scope.model));
  }
}
