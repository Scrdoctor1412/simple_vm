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

Run `flutter pub get`. To fetch a newer commit on `dev`, run
`flutter pub upgrade simple_vm`. Pin `ref` to a commit for a reproducible
build. The current version is `0.0.1-dev.2`.

## Quick start

Put this counter in your Flutter app's `lib/main.dart`, then run `flutter run`.
It uses Flutter widgets and the SimpleVM package.

```dart
import 'package:flutter/widgets.dart';
import 'package:simple_vm/simple_vm.dart';

void main() {
  runApp(
    const Directionality(
      textDirection: TextDirection.ltr,
      child: ColoredBox(
        color: Color(0xFFFFFFFF),
        child: DefaultTextStyle(
          style: TextStyle(color: Color(0xFF1B1B1B), fontSize: 20),
          child: CounterPage(),
        ),
      ),
    ),
  );
}

class CounterModel extends SimpleViewModel {
  final _count = state(0);

  int get count => _count.value;

  @override
  void onInit() => own(_count);

  void increment() => _count.update((count) => count + 1);
}

class CounterPage extends SimpleView<CounterModel> {
  const CounterPage({super.key});

  @override
  CounterModel create() => CounterModel();

  @override
  Widget build(BuildContext context, CounterModel vm) => Center(
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        const CounterLabel(),
        GestureDetector(
          onTap: vm.increment,
          child: const Padding(
            padding: EdgeInsets.all(16),
            child: Text('Increment'),
          ),
        ),
      ],
    ),
  );
}

class CounterLabel extends SimpleComponent<CounterModel> {
  const CounterLabel({super.key});

  @override
  Widget build(BuildContext context, CounterModel vm) {
    return Text('Count: ${vm.count}');
  }
}
```

`CounterPage` creates and owns the model. `CounterLabel` finds that model
through its ancestor and tracks the `count` read. Tapping **Increment**
updates the label through its own reactive rebuild boundary.

See the [usage guide](doc/usage.md) for immutable state, borrowed models,
async updates, cleanup, and testing.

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
