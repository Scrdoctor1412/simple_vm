# SimpleVM

Reactive MVVM for Flutter. Flutter 3.50.3 and Dart 3.14.3 are the current SDK
baseline.

## Install the development build

Add a Git dependency to your Flutter app's `pubspec.yaml`.

```yaml
dependencies:
  simple_vm:
    git:
      url: https://github.com/Scrdoctor1412/simple_vm.git
      ref: dev
```

Run `flutter pub get`. The current version is `0.0.1-dev.2` and the API may
change during development. Pin `ref` to a commit for a reproducible build.

## Counter

Create state on a view model, read it in a view, and call model methods from
event callbacks. Use a `SimpleComponent` when a region of a view needs its own
rebuild boundary.

```dart
import 'package:flutter/widgets.dart';
import 'package:simple_vm/simple_vm.dart';

class CounterModel extends SimpleViewModel {
  final _count = state(0);

  int get count => _count.value;

  @override
  void onInit() => own(_count);

  void increment() => _count.value++;
}

class CounterView extends SimpleView<CounterModel> {
  const CounterView({super.key});

  @override
  CounterModel create() => CounterModel();

  @override
  Widget build(BuildContext context, CounterModel vm) => GestureDetector(
    onTap: vm.increment,
    child: Text('Count ${vm.count}'),
  );
}
```

Views dispose models they create. Use `SimpleView.borrowed` to pass an initialized
model owned by a screen, feature, or session. Use constructor injection to
share state across view models.

## Run the example

```sh
cd example
flutter pub get
flutter run -d chrome
```

The app demonstrates a dashboard, an async product search and checkout, and
two chat windows with shared messages and separate drafts. See the
[use case matrix](doc/use-cases.md) for the example and test coverage.

### Android and iOS

Run these commands from `example/` after `flutter pub get`.

| Target | Command |
| --- | --- |
| Android debug APK | `flutter build apk --debug` |
| iOS Simulator on macOS with Xcode | `flutter build ios --simulator --debug` |

Run `flutter devices` to list connected devices, then run
`flutter run -d <device-id>` from the same directory.

- [API and lifecycle specification](doc/specification.md)
- [Benchmark runner](https://github.com/Scrdoctor1412/simple_vm/tree/dev/benchmark)

## License

SimpleVM is licensed under the [MIT License](LICENSE).
