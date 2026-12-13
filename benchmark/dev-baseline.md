# Development baseline

Engine source revision `beb4e3ecc9ab2d432456e215c238700ca0cff521`.
Measurements use Flutter 3.50.3 and Dart 3.14.3.

## Correctness and cleanup

- All 20 package tests and 8 example tests passed on the Windows Flutter VM.
- The example stress test ran 40 chat cycles. It delivered 960 tokens
  through a shared session, checked one render per live window per batch,
  and dropped tokens queued immediately before and produced after logout.
  Each cycle settled the old login, canceled one subscription before the
  source closed, and disposed all three window models exactly once. The
  reopened window started with an empty draft.
- The package tests exercised 24 moves between different model scopes, 64
  same-frame unmounts with queued invalidation, and 2,048 failed tracking
  scopes followed by recovery and removal of obsolete edges.

See the [chat stress test](../example/test/chat_streaming_stress_test.dart)
and [package correctness tests](../test/correctness_test.dart).

## Chrome profile

Chrome 159.0.8154.58 ran headlessly on Windows build 26100 with an Intel
Core i5-13500 and a 1264×805 CSS viewport at device pixel ratio 1. The 35
trials used 120 warm-up frames and 600 measured frames each. All 21,000
measured frames were part of trials with the expected rebuild count.

Timing columns are medians of per-trial percentiles, in milliseconds.
Engine coverage is the count of matched build and raster samples out of
3,000 measured frames per row.

| Workload | Adapter | Wall P95 | Wall P99 | Engine build P95 | Engine raster P95 | Engine samples |
| --- | --- | ---: | ---: | ---: | ---: | ---: |
| Large tree | SimpleVM | 7.60 | 8.20 | 4.30 | 1.90 | 2,956 |
| Large tree | ValueNotifier | 7.50 | 8.30 | 4.70 | 2.00 | 2,979 |
| Streaming batch | SimpleVM | 7.80 | 8.70 | 4.00 | 1.00 | 2,979 |
| Streaming batch | ValueNotifier | 8.00 | 8.70 | 3.80 | 0.90 | 2,958 |
| Dynamic branch, two levels | SimpleVM | 46.70 | 66.90 | 44.60 | 2.10 | 2,975 |
| Dynamic branch, two levels | ValueNotifier | 36.40 | 57.50 | 34.30 | 2.00 | 2,978 |
| Dynamic branch, one component | SimpleVM | 47.90 | 59.40 | 45.10 | 2.30 | 2,960 |

The dynamic workloads exceeded the 33.3 ms local screening budget on this
configuration. The engine build durations identify where to investigate
first. The one-component workload is a separate SimpleVM measurement with
the same writes and leaf rebuild counts as the two-level workload.

## Windows native profile

The same machine ran 15 native profile trials with 60 warm-up frames and
300 measured frames per trial. All 4,500 measured frames had matching engine
timings. All trials matched the expected rebuild count.

| Workload | Adapter | Wall P95 (ms) | Wall P99 (ms) | Engine build P95 (ms) | Engine raster P95 (ms) |
| --- | --- | ---: | ---: | ---: | ---: |
| Streaming batch | SimpleVM | 7.66 | 8.36 | 2.15 | 3.82 |
| Streaming batch | ValueNotifier | 7.35 | 7.82 | 1.75 | 2.78 |
| Dynamic branch, two levels | SimpleVM | 14.87 | 22.35 | 12.36 | 8.06 |
| Dynamic branch, two levels | ValueNotifier | 12.88 | 15.91 | 9.28 | 8.03 |
| Dynamic branch, one component | SimpleVM | 12.69 | 19.38 | 8.94 | 7.97 |

To reproduce the Windows selection, pass
`--library=simpleVm,valueNotifier`, `--scenario=streaming,dynamicBranch,dynamicDirect`,
`--warm=60`, `--frames=300`, and `--repeat=3` to the native executable.

## Dart VM diagnostics

Each value is the median of three JIT trials after warm-up. GC coverage
includes concurrent collector activity. The allocation profile covers the
Dart VM workloads separately from Flutter profile frame timing.

| Workload | Operations per trial | Elapsed (ms) | Allocation (MiB) | GC coverage (ms) |
| --- | ---: | ---: | ---: | ---: |
| Dynamic dependency changes | 10,000 | 4.59 | 50.91 | 0.00 |
| 10k-item immutable snapshots | 1,000 | 85.61 | 55.45 | 11.95 |
| Cross-model propagation | 100,000 | 14.10 | 64.54 | 5.04 |
| Create and dispose | 25,000 | 42.38 | 61.00 | 30.06 |

The allocation profile reported zero increase in live `SimpleState`,
`ReactiveNode`, `ReactiveObserver`, and test source models after GC in all
three create-and-dispose trials. Widget and stream cleanup in the chat test
is checked with lifecycle counts.

## Local raw data

- `results/dev-baseline-web.json`
- `results/dev-baseline-windows.jsonl`
- `results/dev-baseline-dart-vm.json`

See the [benchmark runner instructions](README.md) to reproduce these files.
