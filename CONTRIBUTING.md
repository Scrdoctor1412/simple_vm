# Contributing

Use Flutter 3.50.3. The version is pinned in `.fvmrc`.

```sh
flutter pub get
dart format --output=none --set-exit-if-changed lib test
flutter analyze --fatal-infos
flutter test test
cd example
flutter test test
```

For lifecycle and tracking changes, add a regression test for the specific
state sequence or widget-tree operation. Keep production exports in
`lib/simple_vm.dart` and external comparison packages under `benchmark/`.

The [specification](doc/specification.md) describes the current API and
semantics.
