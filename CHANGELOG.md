# Changelog

## 0.0.1-dev.2

- Rename the public types to `SimpleView`, `SimpleComponent`,
  `SimpleViewModel`, and `SimpleState` so they can share an unprefixed import
  with Flutter. The cell factory remains `state(initialValue)`.

## 0.0.1-dev.1

- Add reactive state cells, view models, views, and components.
- Validate automatic dependency tracking, same-type model binding, and
  ownership with executable feasibility tests.
- Add example workflows and reproducible benchmark tooling.
