# Changelog

## 1.2.1 — 2026-12-09

- Close the popover when you click outside it, instead of only when you click the menu bar icon again. A ⌘⇧4 screenshot of the popover, or a Remove or Settings alert it opened, does not close it.

## 1.2.0 — 2026-12-08

- Fix ⌘V / ⌘C / ⌘X / ⌘A / ⌘Z in the Add/Edit account window (paste no longer needs right-click).
- Split budgets into provider pools: DashScope (`dashscope` + `dashscope_claude`) and Huawei (`huawei` + `huawei_claude`). Each pool shows its provider budgets, what is left after the key budget is taken into account, and a warning colour driven by the fullest provider budget.
- Show skill usage from the gateway's skill tracker (`/v1/skill-tracker/my-usage`): uses, share, first and last use, per account and merged on the Overview.
- Show per-model usage detail: tokens, input/output cost split, share of spend, cost per request and per 1M tokens.
- Show provider routing weight under Provider access.
- `build.sh` now works from a fresh clone (it creates `.build/`).

## 1.1.1 — 2026-08-05

- Replace the nested menu interface with a native SwiftUI popover containing Overview, Accounts, and Activity.
- Preserve existing quota requests, account storage, calculations, refresh behavior, and keyboard shortcuts.
- Correct uncapped accounts so they no longer appear to be loading indefinitely.
- Distinguish complete refresh failures from partial failures in session activity.
- Use stable SwiftUI row identities and semantic, scalable typography.
- Keep the app compatible with macOS 12 and free of third-party runtime dependencies.

## 1.1.0

- Introduce Bifrost virtual-key quota support and universal release packaging.
