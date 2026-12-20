# Visual Archive & Google Drive Policy

*Owner approved December 20, 2026.* Replaces mandatory Drive byte-readback archival for disposable build and QA folders.

## What goes in Google Drive

- **Keep in Drive:** Final approved marketing masters (trailers, key art, store preview cuts), business/legal records, and historical archives already uploaded under Drive folder `1ZA3qt4iYqbsKra5ysViKoqXatZR5NPVv` (including the retired October gallery baseline `1VKhhEvmAfblvl5ULHOtApBzxhUDZq6h0` and the Dec 20 store media/web evidence archive `1oINQOyWLUliiAs26-O37nhjuNSKtYm7R`).
- **Do NOT upload to Drive:** Disposable build outputs, intermediate caches, `.godot` imports, routine smoke-test screenshots, or deleted build hash indexes. Git already versions source code and art.

## Local cleanup

- Treat `qa_shots/` as disposable scratch storage, except `qa_shots/marketing-pilot/` (owned by the daily Growth Engine) and the tiny `docs/design-system/` reference snapshots (`daily-ice-heading-20261022`, `typography-polish-20261022`, `daily-ui-refinement-20261022`, `design-system-20261023`, `design-system-rollout-20261023`).
- Delete old routine QA folders directly once checks pass and the change is integrated — no `CURRENT` pointer update, ZIP chunking, or cloud readback verification is required.
- Commit only small text/JSON receipts (`< 20 KB`) under `docs/review/`. Keep binary media, `.zip` bundles, and raw captures out of Git.

## On-demand archive helper

The existing `tools/qa/retire_visual_cache.py` and `tools/qa/restore_visual_archive.py` scripts remain in place strictly for restoring or inspecting older Drive archives when needed.
