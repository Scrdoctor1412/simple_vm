import 'package:flutter/widgets.dart';

import '../core/view_model.dart';
import 'reactive_element.dart';

/// Builds a reactive widget with a view model scoped to its descendants.
abstract class View<VM extends ViewModel> extends Widget {
  const View({super.key}) : _borrowed = null;

  /// Uses an active model owned by the caller.
  const View.borrowed(VM model, {super.key}) : _borrowed = model;

  final VM? _borrowed;

  /// Creates a model owned by this view's element.
  @protected
  VM create() => throw UnimplementedError('Override create in an owned View.');

  @protected
  Widget build(BuildContext context, VM vm);

  @override
  ComponentElement createElement() => _ViewElement<VM>(this);
}

final class _ViewElement<VM extends ViewModel> extends ReactiveElement {
  _ViewElement(View<VM> super.widget);

  VM? _owned;

  @override
  View<VM> get widget => super.widget as View<VM>;

  @override
  Widget build() {
    final configuration = widget;
    final borrowed = configuration._borrowed;
    final VM model;
    if (borrowed != null) {
      if (identical(borrowed, _owned)) {
        throw StateError('Cannot borrow the model owned by this view.');
      }
      checkActive(borrowed);
      _disposeOwned();
      model = borrowed;
    } else {
      model = _owned ?? _createOwned(configuration);
    }
    final child = track(() => configuration.build(this, model));
    return ViewModelScope<VM>(model: model, child: child);
  }

  VM _createOwned(View<VM> configuration) {
    final model = configuration.create();
    initializeOwned(model);
    return _owned = model;
  }

  void _disposeOwned() {
    final model = _owned;
    _owned = null;
    model?.dispose();
  }

  @override
  void unmount() {
    super.unmount();
    _disposeOwned();
  }
}

final class ViewModelScope<VM extends ViewModel> extends InheritedWidget {
  const ViewModelScope({required this.model, required super.child, super.key});

  final VM model;

  @override
  bool updateShouldNotify(ViewModelScope<VM> oldWidget) =>
      !identical(model, oldWidget.model);
}
