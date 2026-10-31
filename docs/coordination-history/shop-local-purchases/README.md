# Shop worktree reconciliation

Reconciled October 30, 2026. Current game/runtime remains in analytics-funnel. No older shop runtime or release tooling was overlaid on current code.

- Useful art/provenance and review files missing in main now live at their original repository-relative paths. Conflicting historical versions are under `source/` here. The exact relocation map is linked below.
- [Preserved design guide](../../../qa_shots/design-system-20261023/guide/index.html) and its21 evidence files now live in main. Its original catalogue is [preserved here](source/docs/design-system/system.json). Current analytics evidence links point directly to main.
- Two historical iOS Metal probes are now in `tools/dev/ios_simulator_metal/`.
- Native engine/SDK source checkouts are consolidated under `build/preserved-native-source/shop-local-purchases/`, retaining their history and working files. See the native relocation receipt for pre-existing Git limitations.
- Shop worktree was removed after source verification. Its Git branch remains. Retained build/release artifacts live in `build/retired-shop-outputs/`; retained historical QA lives in `qa_shots/retired-shop-outputs/`. Eight obsolete40s-era QA installers and regenerable workspace caches were discarded. The retained QA registration now points to main.
- Removal receipt: `/Users/ninja/.codex/archive-receipts/waddle-wars/shop-retirement-20261030/receipt.json`. Actual net space gained4.78GB; measured free space59.97GB. No savings claimed for files relocated into main.

Exact relocation and validation receipts: `/Users/ninja/.codex/archive-receipts/waddle-wars/worktree-reconciliation-20261030/`.

[Verified Drive preservation of65 historical source/record originals](https://drive.google.com/file/d/1zqckchnhMhqfoI7zdvhBcWB5DHlan8DA/view). Other unique originals retain their existing archive/Git identities in the reconciliation receipt.
