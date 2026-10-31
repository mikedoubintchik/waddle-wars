# Build cleanup enforcement — October 25

Cleanup was a written instruction, but builds could return success without
executing it. Fresh candidate caches/source snapshots and unmanaged retained QA
temporary projects kept consuming space between manual cleanup passes.

Installed an executable batch gate in all three existing checkouts:

- Build preparation, export, signing and validation share one serialized batch.
- Cleanup runs automatically after successful replacement checks. A cleanup
  failure leaves a pending receipt and blocks another batch until reconciled.
- Exact output paths/platform are checked before mutation. Current + fallback
  outputs, one warm cache and shared QA restore are explicit. Eight existing
  current/fallback build/QA roots are registered, so they cannot be forgotten.
- Retire only sealed verified duplicates, archived whole folders, or proven
  regenerable Gradle caches. Unknown or changed files stay local. Signed
  packages, archives, signing files, active source/worktrees and devices stay safe.
- Unchanged sealed files use identity checks rather than another full hash pass,
  download or restore. Each receipt reports actual free-space change separately
  from logical file sizes. Partial cleanup cannot excuse an entire stale release
  batch's source/cache tree.
- Two legacy QA scripts now keep their project inside the tracked batch. Dusk
  raster uses one source/project copy instead of retaining two copies.

**Verified:** 36 new retention/real-CLI tests; existing release suites
616 primary / 651 shop / 710 analytics; 49 QA tests. Zero failures/skips.
All affected Python/shell syntax and changed-path whitespace checks pass.
Independent safety review closed its material findings. New helper bytecode
from this task's tests was cleaned up.

No existing build, QA original, source worktree, signed release, signing file or
device state was deleted. No new build, release, media capture, Drive upload,
archive CURRENT update or full replacement backup was created.

**Available space:** 10.76 → 11.56 GB during this task. This is a
prevention change; no artifact-cleanup savings are claimed from unrelated disk
activity. First real future build using the gate remains an operational check;
fixture tests exercised real child processes, CLI rejection and automatic cleanup.

[Producer workflow](/Users/ninja/Fun/waddle-wars/tools/storage/README.md) ·
[Exact changed paths, hashes and validation](/Users/ninja/Fun/waddle-wars/docs/review/build-cleanup-enforcement-20261025/completion.json) ·
[Initial retained-output registration](/Users/ninja/Fun/waddle-wars/docs/review/build-cleanup-enforcement-20261025/initial-registration.json)

Normal CLI entrypoints enforce the gate. New helpers, Python library calls and
arbitrary raw compiler commands must join it as required by all three AGENTS.md
files; a repository script cannot universally intercept arbitrary shell commands.
