# Native iOS performance observer

Despite this historical directory name, observer supports physical iPhone and Simulator. Install only into a copied RevenueCat Debug candidate:

```sh
python3 tools/dev/ios_simulator_metal/install_observer.py PATH_TO_COPIED_CANDIDATE
```

Installer requires existing candidate receipt, exact isolated save name, and Test Store mode; it appends the observer after existing autoloads. Source project and quality settings remain unchanged. Export that copied candidate normally. Runtime guard additionally requires iOS and Debug. No accounts, device identifiers or arbitrary file paths are emitted.

Launch manually, or set `WADDLE_QA_COLD_RUN=1` to call actual `Game.start_runner()` after the real menu is ready. Supply `WADDLE_QA_PROCESS_START_UNIX_US` from an independently recorded process launch timestamp on the same clock as the phone. Alternatively pass that timestamp to the analyzer. Missing, contradictory or future timestamps fail; engine tick zero is never treated as process startup. A host timestamp requires independently established host/device clock agreement. A timestamp captured just before launch is conservative but includes launch-command overhead.

Collect the single process's complete stdout/stderr, including error/crash output. Observer also writes `user://native-ios-performance.jsonl`; that file alone cannot establish absence of external process errors. Records are prefixed `[native_ios_perf]`, each under 900 UTF-8 bytes, maximum 600 records. Physical device/Simulator is a boolean, not an identifier.

Each live rendered frame contributes its wall-clock `frame_post_draw` interval independently of the one-second state reports. Paused, covered, recovery, pre-build and non-running frames do not enter performance batches. Any interruption resets the contiguous warmup. After 30 live warmup frames, each non-overlapping 120-frame batch records nearest-rank p50/p95, maximum, sum, sample count and increasing distance. These are rendered-frame callback intervals, not GPU-fence or hardware display-present timestamps. Slow intervals are retained; no clamping or performance-setting mutations occur.

Quality readback requires actual Metal driver/adapter, native window/backing/RD texture dimensions, 3D scale 1, effective quality/shadows/particles high, requested MSAA 4x and actual Viewport MSAA 4x. Unknown actual texture dimensions fail acceptance. Native target must remain unchanged. Independent visual review still required.

```sh
python3 tools/dev/ios_simulator_metal/analyze_performance.py SINGLE_PROCESS_COMPLETE_LOG \
  --process-start-unix-us EXTERNALLY_RECORDED_TIMESTAMP \
  --fresh-app-data --output ANALYSIS_JSON
python3 -m unittest discover -s tools/dev/ios_simulator_metal -p test_analyze_performance.py -v
```

`--fresh-app-data` is an explicit assertion backed by external preparation evidence; observer cannot infer cache freshness. Acceptance requires clean process logs, zero recovery, actual uncovered unpaused moving Runner within 15,000 ms of process start, and p95 at most 33.4 ms for every valid measured batch. Menu-to-game and route-to-game timing are separate report fields. No thresholds are configurable or lowered to obtain a pass. The report omits original log text. Native observer parsing and hardware results must be checked by device owner; offline tests do not establish those results.
