# Lean Visual QA Guide

*Owner approved December 20, 2026.* Replaces mandatory 67-page (134-view) comparison gallery rebuilds on routine changes.

## Default QA pass (5–10 minutes)

1. Follow `docs/design-system/README.md` for colors, typography, snow/ivory card materials, and responsive bounds.
2. Run affected local unit/logic tests once after edits.
3. Smoke-check **changed screens only** at representative desktop (`1440x900` or `1280x720`) and touch-phone (`390x844` or `430x932`) viewports with zero console/runtime errors.
   - Set CDP viewport and touch emulation **before** Godot starts; changing `navigator.maxTouchPoints` afterward produces inaccurate touch scaling.
4. Keep at most a few small screenshots under `qa_shots/<topic>/` while reviewing, then delete temporary QA exports once verified. Do not keep permanent 1+ GB local gallery restores.

## When to run the full 67-page gallery

Reserve `tools/qa/gallery_iteration.py` strictly for **explicit owner-requested multi-screen UI overhauls** (or major theme/typography refactors touching shared style code across most pages). Routine copy tweaks, bug fixes, performance diets, telemetry updates, and store/marketing changes never need a full catalogue rebuild.

When you do run `gallery_iteration.py` on demand, use a Python interpreter with Pillow installed and run it inside `python3 tools/storage/build_batch.py exec --platform qa --current <dir> -- <command>`.
