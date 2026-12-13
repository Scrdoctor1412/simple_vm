# SimpleVM benchmarks

Use Flutter 3.50.3, Chrome, and Node.js 22 or later. The benchmark package's
lockfile records all comparison dependencies.

See the [development baseline](dev-baseline.md) for measured results and
stress-test coverage, and the [tracking experiment](tracking-experiment.md)
for the first engine optimization measured against that source revision.

```sh
flutter pub get
flutter build web --profile --no-web-resources-cdn
node tool/run-web.mjs --chrome=/path/to/chrome
dart --enable-vm-service=0 run tool/core_benchmark.dart results/dart-vm.json
```

Run these commands from `benchmark/`. The web runner defaults to nine
adapters, three repetitions, twelve warm-up frames, and 48 sample frames per
trial. It rotates adapter order across repetitions. Pass
`--library=simpleVm,valueNotifier`, `--scenario=largeTree,fanout`,
`--frames=120`, or `--output=/path/to/result.json` to change the run. Use
`--build-dir=/path/to/profile-build` to select a compiled build for A/B runs.

The adapters cover SimpleVM, local `setState`, `ValueNotifier`,
`ChangeNotifier`, Provider, GetX, Riverpod, Cubit, and Signals Flutter. They
render equal-sized leaves with the same subscriptions per scenario. The
high-rate workload writes 16 cells per frame. The streaming workload sends
the same writes through a Dart stream. Wall timings cover writes through the
end of the Flutter frame. Engine build, raster, and total durations are
reported separately for the measured frames with matching engine samples.
`engineSampleFrames` records that coverage.

The six comparative scenarios share the same widget and subscription shapes.
`dynamicBranch` uses two levels: an observer for the gate and an observer
for the selected value. `dynamicDirect` measures the same reads and writes
with one SimpleVM component that selects and reads the branch in its build.
The runner executes that scenario only with the SimpleVM adapter. Both
scenarios check the exact rebuild count from the gate switches and cell writes.

For deeper comparison of P95 and P99, increase the sample and warm-up counts
and keep the device, SDK, renderer, and workload fixed.
When capturing a Git baseline, pass
`--dart-define=SIMPLE_VM_ENGINE_COMMIT=<commit>` to the build command to store
the engine revision in every profile trial.

```sh
node tool/run-web.mjs --chrome=/path/to/chrome --library=simpleVm,valueNotifier --scenario=largeTree,streaming,dynamicBranch,dynamicDirect --warm=120 --frames=600 --repeat=5 --output=results/dev-baseline-web.json
```

The local web screening budgets are a median trial P95 wall sample of
16.7 ms for sparse, large tree, high-rate, and streaming scenarios and
33.3 ms for 1,000-subscriber fanout and shared branch changes. Require exact
rebuild counts where the harness lists `expectedRebuilds`. These thresholds
use 60 Hz and 30 Hz frame budgets for two different kinds of workloads.
Throughput varies with the machine's frame pacing and renderer.

The web runner writes frame samples and browser and machine configuration to
`results/web-profile.json`. The Dart VM runner covers dynamic subscriptions,
immutable 10k-item copies, cross-VM propagation, and repeated construction and
disposal. The VM run includes JIT warm-up, allocation profiles, and GC
events. GC wall time is the union of recorded GC timeline intervals during
the measured workload, including concurrent GC. The browser heap snapshots
bracket a whole run and measure aggregate browser heap use. The Dart VM
output also records the change in live counts for tracked classes between
the pre-run and post-run GC snapshots.

## Windows profile

With the Visual Studio C++ desktop workload installed, generate a Windows
runner from a clean checkout of `benchmark/` and run the same adapters.

```powershell
flutter create --no-pub --platforms=windows --project-name=simple_vm_benchmark .
flutter pub get
flutter build windows --profile --no-pub
$output = Join-Path (Get-Location) 'results\windows-profile.jsonl'
$app = 'build\windows\x64\runner\Profile\simple_vm_benchmark.exe'
Start-Process -FilePath $app -ArgumentList ('"--output=' + $output + '"'),'--frames=24' -WindowStyle Hidden -Wait
```

The executable writes one JSON line per trial to the output path and exits
when the run is done. The command uses the same warm-up and repetitions as
the Chrome profile, with 24 sample frames per trial.
