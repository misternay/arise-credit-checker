# Arise Credit Checker

A minimal, **native macOS menu bar app** — written in Swift, AppKit, and SwiftUI,
with zero runtime dependencies and no Python. Click the menu-bar total and a
compact dark popover shows the remaining credit on every Arise (LiteLLM) API
key you add.

It polls each account's gateway:

```
GET <base_url>/api/governance/virtual-keys/quota
Authorization: Bearer <your-key>
```

…and computes **remaining = effective budget − current usage** (USD). Keys with
no budget cap show their uncapped usage state instead.

---

## Install

### Option A — Homebrew (recommended)

```bash
brew install --cask misternay/tap/arise-credit-checker
```

Then clear the quarantine flag and open from Spotlight / Launchpad:

```bash
xattr -dr com.apple.quarantine "/Applications/Arise Credit.app"
```

> **Why the `xattr` step?** This app is **unsigned** (no paid Apple Developer
> ID). Homebrew downloads it with the `com.apple.quarantine` flag attached, and
> on macOS 12+ an unsigned + quarantined app is reported as **"damaged and can't
> be opened"** — macOS will offer to move it to Trash, even though the download
> is perfectly intact. The `xattr` line clears that flag and the app opens
> normally.
>
> *(Older Homebrew versions supported `brew install --cask --no-quarantine`,
> but Homebrew 4.4+ removed that flag, so the `xattr` line is the reliable
> method.)*

### Option B — Download

Grab the latest `.dmg` from the
[Releases page](https://github.com/misternay/arise-credit-checker/releases):

1. Open the `.dmg` and drag **Arise Credit.app** to **Applications**.
2. **First launch only** — this app is **unsigned** (no paid Apple Developer ID),
   so on macOS 12+ macOS will report it as **"damaged and can't be opened"** and
   offer to move it to Trash. The download is fine — that message is macOS's way
   of blocking an unsigned, quarantined app. Clear the quarantine flag and it
   opens normally:
   ```bash
   xattr -dr com.apple.quarantine "/Applications/Arise Credit.app"
   ```
   (On macOS 11 Big Sur and earlier the old right-click → **Open** → confirm
   workflow still works; on 12+ the `xattr` line is the reliable path.)

### Option C — Build from source

```bash
git clone https://github.com/misternay/arise-credit-checker
cd arise-credit-checker
./build.sh
open ".build/Arise Credit.app"
```

Requires Xcode Command Line Tools (`xcode-select --install`).

Run the model verification checks with:

```bash
./test.sh
```

---

## Features

- **Native SwiftUI popover** — one click opens Overview, Accounts, and Activity.
- **Multiple accounts** — each key gets a status row and expandable details for
  budgets, providers, rate limits, models, and the existing edit/remove actions.
- **Provider budget pools** — DashScope and Huawei budgets (including their
  `*_claude` routes) side by side, clamped to what the key budget still allows.
- **Skill usage** — uses, share, and first/last use per skill, read from the
  gateway's skill tracker (`/v1/skill-tracker/my-usage`).
- **Usage by model** — tokens, input/output cost, share of spend, and cost per
  request and per 1M tokens.
- **Status-aware dashboard** — healthy, warning, critical, uncapped, loading,
  and error states are described with text and semantic color.
- **Session activity** — refreshes and account changes are visible without
  introducing new history persistence.
- **Persistent actions** — Add Account, Refresh, Settings, and Quit stay
  reachable at the bottom of the popover.
- **Native Add/Edit windows** — real `NSTextField` + `NSSecureTextField`, not text prompts.
- **Keyboard shortcuts** — ⌘N add account · ⌘R refresh · ⌘Q quit.
- **Auto-refresh** every 5 minutes.
- **Defensive parser** — reports HTTP, HTML, empty-body, and JSON decoding
  failures clearly, preserves ISO-8601 reset dates, and dumps the raw response
  to disk for debugging.
- **Native and dependency-free** — no Python, Electron, webview, or third-party
  runtime package.

---

## Requirements

- macOS 12.0+
- (Building from source only) Xcode Command Line Tools (`xcode-select --install`)

Once installed by any method above, a key icon and current total appear in the
menu bar. Click it → **Add Account… (⌘N)** → paste your key.

---

## Releasing a new version

Maintainers cut a release with:

```bash
# 1. bump version
VERSION="1.1.1"
/usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $VERSION" Info.plist

# 2. build universal .zip + .dmg + sha256sums into dist/
./build-release.sh "$VERSION"

# 3. publish (uploads assets, creates tag)
gh release create "v$VERSION" dist/*.zip dist/*.dmg dist/sha256sums.txt \
    --title "v$VERSION" --notes "..."

# 4. update the Homebrew cask at misternay/homebrew-tap:
#    bump version + replace sha256 with the new zip's checksum
```

---

## How it looks

![Arise Credit Checker Preview](preview/preview.png)

The redesigned popover keeps the dense dark hierarchy of CodexBar while keeping
Arise-specific information in three sections. Overview summarizes total credit,
the DashScope and Huawei provider budgets, account health, skill usage, and
spend by model; Accounts expands every API response; Activity records this
session's refresh and account events. (Screenshot uses demo data.)

---

## Where data is stored

`~/Library/Application Support/Arise Credit/settings.json` — a plain JSON file
listing your accounts (same schema the earlier Python prototype used).

A debug dump of the last API response is written to
`~/Library/Application Support/Arise Credit/last_response.json` on every fetch.
If a key ever shows ⚠️ "could not parse", inspect that file to see exactly
what your gateway returned.

## Run at login

The build produces a real `.app` bundle, so:
**System Settings → General → Login Items → add “Arise Credit.app”.**

---

## Project layout

```
.
├── Sources/AriseCreditChecker/main.swift   # AppKit lifecycle and menu-bar entry point
├── Sources/AriseCreditChecker/CreditDashboardModel.swift
├── Sources/AriseCreditChecker/CreditService.swift
├── Sources/AriseCreditChecker/Views/       # SwiftUI popover and reusable components
├── Tests/ModelChecks.swift                  # capped, uncapped, and failure-state checks
├── Info.plist                              # bundle metadata; LSUIElement=true (no Dock icon)
├── build.sh                                # compiles to .build/Arise Credit.app
├── test.sh                                 # compiles and runs model checks
└── README.md
```

The application remains dependency-free and uses only the macOS SDK; the source
is split by responsibility so the presentation shell can evolve without
changing API or persistence behavior.

## Customising

| What                | Where                                  |
|---------------------|----------------------------------------|
| Default gateway URL | `Sources/AriseCreditChecker/AppConfiguration.swift` |
| Poll interval       | `AppConfiguration.pollInterval` (default 300 seconds) |
| API and parsing     | `Sources/AriseCreditChecker/CreditService.swift` |
| Dashboard totals    | `Sources/AriseCreditChecker/CreditDashboardModel.swift` |

## License

MIT.
