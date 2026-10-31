# Challenge calibration — WW-CHALLENGE-CALIBRATION r2

Status: implemented; all seven affected fixtures passed across the coordinator's initial batch and one focused cloud rerun. Final gallery/release gates remain coordinator-owned. No export, browser, commit, push or live action performed by this worker.

Base: `d821cd28b6ff99eb8c28e231183206ca41d60a8b` in `/Users/ninja/.codex/worktrees/analytics-funnel/waddle-wars`. Root's independent `project.godot` native flag remains untouched. Root confirmed the existing `qa_shots/native-analytics-release` turn-start snapshot covers this request.

## Bounded change

| Active board | Distance | Fish | Action when feed is proven | Fallback |
|---|---:|---:|---|---|
| First | 600 m | 80 | Jump over 15 obstacles | Same |
| Second | 1,200 m | 150 | 50 lane changes | Jump over 20 obstacles |
| Third | 1,800 m | 250 | Slide under 6 barriers | Jump over 30 obstacles |

Distance, fish and actions accumulate **while that board is active**, across runs. They are not lifetime totals and do not imply reaching a biome in one run. New boards teach jump → lane change → slide; no late-tier tuning. Existing route geometry, input logic, timed slide, reward amounts and biome thresholds are unchanged.

## Why six slides

Read-only route audit found 36 m chunks, four warmup chunks and 12 introductory chunks. Opening patterns contain no overhead bars. Chunk 12 is always an authored ridge/block/ramp route, also without bars; earliest possible overhead row is chunk 13 + 4.5 m, or **472.5 m**. Its random choice is not guaranteed.

Day spans 50 chunks: 12 introductory, ten authored routes and 28 eligible random chunks. An easy slide gallery offers two candidate rows at 4.5 m and 20.5 m into its chunk; later galleries can have three, while tunnels can have one or two. Placement constraints can reject candidate rows. Fifteen clears can therefore require roughly five to eight gallery chunks; lane changes are available immediately. Six clears corresponds to three easy two-row galleries and removes the disproportionate early gate without counting empty slide inputs.

Twilight does **not** unlock slides. Day and Twilight use the same relevant pattern pool; Cave changes weights. This is authored-opportunity calibration, not measured player retention, RNG-distribution proof or a guaranteed completion distance. Actual clears still require the correct pose at an obstacle's trailing edge without collision/invulnerability credit.

Read-only inputs:

- `scripts/runner/runner_track.gd`: `51eb639ebfc312044a0c12334f9a59a60eadc43175d2a31df1f9b784746dbd75`
- `scripts/runner/runner_config.gd`: `b82bc91d4665eb0f89e2c886d9952644793959a90a83309eb714ba3ba45a76ae`
- `scripts/runner/runner_route_sequences.gd`: `8072fa86bcca137c7312a794968d41e8b76a90003b5617105df9fa2d7e95e466`

## Save and reward contract

- Pacing marker advances to v4. Only exact recognized starter shapes calibrate unfinished targets; custom, mixed, reordered, extra-metadata and wholly earned boards retain their existing contract.
- Existing stage-two slide boards retain `slide_total` and every recorded clear. Their unfinished target changes from 15 to 6. Existing stage-three lane boards retain 50 lanes; no slide/lane progress conversion occurs.
- Earned rows retain their original target, count and done state. Stars, discoveries, wallet and XP are not granted by menu loading or cloud reconciliation.
- A known old slide board with nine recorded clears and `done=false` loads as nine of six, still unearned. At the next real `begin_run`, existing durable settlement completes it and grants the normal board reward once. Reload/retry does not repeat it. Existing `runner_board:2` receipts prevent fish/XP duplication after recovered pre-completion rows.
- Cloud aliases cover v1–v4, preserving maximum raw counts even above the new target and retaining earned historical targets. Different action IDs never donate progress.
- Runtime and cloud share an exact known-marker guard: finite numeric integer 0–4; missing marker uses legacy 0. Future, fractional, negative, string, null and boolean markers cannot authorize calibration. This guard closes the specific v4 migration ambiguity found during independent review.

## Evidence and remaining checks

Actual validation: `git diff --check` passed; independent read-only course audit and migration review completed. Coordinator's initial isolated engine batch passed six fixtures; the new cloud test failed two assertions because its raw nested-Dictionary equality rejected equivalent numeric counter representations. Runtime merge logic was correct and remains unchanged in r2.

The focused correction compares every ledger key/value, allowing only equivalent numeric representations. Eleven new negative/positive controls cover changed credits, debits, purchases, rewards, lineage, ancestry, extra fields, numeric-lookalike types and a same-balance ledger with changed counters. The original target/count/done/star/fish/XP assertions remain, with wallet validity added. Independent focused review accepted this correction.

Granted isolated rerun `./run_tests.sh cloud_save_reconcile` exited 0: **532/532 passed**, no skips. Both directions logged `target=6 progress=9.0 done=false stars=1 fish=125 xp=120 credit_type=3 expected_credit_type=2 raw_wallet_equal=false semantic_wallet_equal=true`. Godot type 3 is float, type 2 is int: existing `_max_tree` converted credit 25 to 25.0. No reward/progress loss occurred. This is a test-comparator correction, not a production merge bug.

Still-valid initial passes: `home_missions_fidelity` 390/390; `runner_progression` 211/211; `runner_repeat_play` 140/140; `runner_repeat_play_ui` 46/46; `runner_repeat_menu` 251/251; `mission_map_progression` 692/692. No runtime files changed after that batch. Combined accepted evidence: **seven fixtures, 2,262 passing assertions**, no skipped selected fixtures. No additional full suite is implied.

Logs retained:

- Initial batch, including honest failure: `challenge-calibration-tests.log`, SHA-256 `bd4ebeb2fe9536881b6db544308bf19406640d0ec614fa9cf687adca283558f9`.
- Focused accepted rerun: `challenge-calibration-cloud-r2.log`, SHA-256 `8a09a4032b07c05a7747344623477b0c1e902f38c7756a039be649d58519df62`.
- Runner evidence: `qa_shots/tests/waddle-wars-tests-32631-22771/`.

Tests added/updated cover the three boards, feed fallbacks, introductory obstacle boundary, earned-row preservation, raw progress below/above six, actual-run settlement, disk reload/retry, durable reward recovery, four-version cloud ancestry, both-direction cloud counts and unknown markers.

Original affected-batch command, retained as a reproduction recipe (already completed; do not rerun unchanged checks):

```sh
cd /Users/ninja/.codex/worktrees/analytics-funnel/waddle-wars
./run_tests.sh cloud_save_reconcile runner_progression runner_repeat_play runner_repeat_menu mission_map_progression home_missions_fidelity
```

The union selects seven fixture labels, including `runner_repeat_play_ui`. `run_tests.sh` makes a temporary project, assigns `waddle-wars-tests-*` custom user data, fresh-imports once, resets only that isolated save between fixtures and retains logs in `qa_shots/tests/`. Do not run individual scenes against real `user://`. Mandatory release/full-workflow checks remain coordinator-owned; this batch is affected-test evidence, not a complete pre-push gate. Final gallery planning/review remains pending coordinator freeze.

## Exact source identity

Six-file binary diff against base SHA-256: `1c5a7bd3a3e8a60ad817c4a1ac9952c03f041599efcbc148d17f039361ccf3ac`. Prior r1 diff was `bcc9f5559e7b1f45694271f041d4017d0c1332443345a13a9a88ef69b8fac863`; r2 changes only the cloud test plus this receipt.

| Changed file | SHA-256 |
|---|---|
| `scripts/runner/runner_mission_pacing.gd` | `1c680865d820067cc12f6df389aa296bd026459255a71518d725ab9fcba13fff` |
| `scripts/runner/runner_missions.gd` | `ed43ded5c58a61a7d81df55d3194bb91774e6452bc7be624680c3231f49b6cdb` |
| `scripts/save/cloud_save_reconciler.gd` | `7d603e5eb498daa8db863963acaca2574fdd224dbffa6dde793ea41a73cbb908` |
| `tests/runner_progression_test.gd` | `907a08bf613b1a1c46632040161de6c15903627b42fe61f8458484565c309de2` |
| `tests/runner_repeat_play_test.gd` | `5a66ad491de63cbb7b6f82c572c2cb050b8d66164d490a56a0769fd1deab3f9c` |
| `tests/cloud_save_reconcile_test.gd` | `7fb3d79014c30d1b684cdd66dbf6c23e6265e6c2febc74227df9f33eaf98251b` |

Cleanup: r1 created no build/capture/cache artifacts. The r2 test runner retired its complete isolated project `/var/folders/bp/nxyjzf810kd6jrsm0dqmm_b40000gp/T/waddle-wars-tests.xurQiM` after the test; absence verified. Retained current/failure logs and runner receipts; no manual broad cleanup or evidence deletion. Available space afterward: 24,026,578,944 bytes (24.03 GB); no before measurement, so no claimed space gain. Test process exited and engine lease returned to coordinator. Existing dirty source preserved.
