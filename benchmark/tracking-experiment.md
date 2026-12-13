# Tracking allocation experiment

The control was built from the engine in `340fc91`. The candidate reuses a
scratch buffer for outer tracking scopes, stores the first two distinct
reads directly, and allocates a set for additional reads. Nested scopes get
their own buffer. Reconciliation keeps the existing behavior for a build
that throws.

## Chrome profile

Both builds used Flutter 3.50.3 and Chrome 159.0.8154.58 on the same Windows
machine. The run order was control, candidate, candidate, control. Each of
the 20 trials used 120 warm-up frames and 600 measured frames. Each trial
matched its expected rebuild count.

Times below are P95 values, in milliseconds, pooled across the two runs of
each build. A switch frame changes the shared gate and rebuilds 1,000 leaves.

| Adapter and workload | Control all frames | Candidate all frames | Control switch frames | Candidate switch frames |
| --- | ---: | ---: | ---: | ---: |
| SimpleVM, dynamic branch with two levels | 39.40 | 38.50 | 62.80 | 56.10 |
| SimpleVM, direct branch in one component | 34.90 | 31.30 | 53.00 | 51.50 |
| SimpleVM, streaming batch | 7.80 | 7.50 | | |
| ValueNotifier, dynamic branch with two levels | 36.90 | 32.10 | 52.50 | 58.00 |
| ValueNotifier, streaming batch | 7.70 | 7.70 | | |

The direct-branch all-frame P95 fell by about 10%. The ValueNotifier
comparison also varied across batches, so the two-level measurements
provide a weaker estimate of the candidate's UI effect. The two-level
SimpleVM result remained above the local 33.3 ms screening budget.

## Dart VM allocations

Reported bytes are median allocation-profile totals over three JIT trials.
They cover the entire measured workload. Elapsed-time changes were mixed
across the JIT workloads.

| Workload | Control allocation (MiB) | Candidate allocation (MiB) | Change |
| --- | ---: | ---: | ---: |
| Dynamic dependencies | 51.06 | 47.17 | −7.6% |
| Cross-model propagation | 57.15 | 48.66 | −14.9% |
| Create and dispose | 61.88 | 57.78 | −6.6% |

Both builds returned to the original tracked live-object counts after GC
in the create-and-dispose trials.

All 29 package and example tests passed with the candidate, including
the two-window chat stress test and regression coverage for repeated,
nested, and overflow reads.

## Reproduce

Build each revision separately using the same Flutter SDK and profile
settings. Run the web runner for each build, changing the build and output
paths while alternating the order shown above.

```sh
node tool/run-web.mjs --chrome=/path/to/chrome --build-dir=build/ab-control --library=simpleVm,valueNotifier --scenario=dynamicBranch,dynamicDirect,streaming --warm=120 --frames=600 --repeat=1 --output=results/tracking-ab-1-control.json
```

The local run saved four `results/tracking-ab-*.json` files and two
`results/tracking-*-dart-vm.json` files. See the [benchmark runner](README.md)
for build and Dart VM commands.
