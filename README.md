<p align="center">
  <img src="Thaila/Resources/AppIcon.svg" width="112" height="112" alt="Thaila App Icon" />
</p>

<h1 align="center">Thaila <a href="https://github.com/sahilverma-dev/thaila/releases"><img src="https://img.shields.io/badge/status-beta-007aff?style=flat-square" alt="Beta" /></a></h1>

<p align="center">
  An open-source, native macOS floating drop shelf — a free Dropover alternative.<br/>
  Drop files, folders, links, text, or images into a compact floating box, switch apps or Spaces, and drag them straight into their destination.
</p>

<p align="center">
  <img src="https://img.shields.io/badge/macOS-26%2B-black?style=flat-square&logo=apple" alt="macOS 26+" />
  <img src="https://img.shields.io/badge/Swift-AppKit%20%2B%20SwiftUI-F05138?style=flat-square&logo=swift&logoColor=white" alt="Swift" />
  <img src="https://img.shields.io/badge/license-MIT-green?style=flat-square" alt="MIT License" />
  <a href="https://github.com/sahilverma-dev/thaila/releases"><img src="https://img.shields.io/github/v/release/sahilverma-dev/thaila?include_prereleases&style=flat-square" alt="Latest Beta Release" /></a>
</p>

> **Beta Notice:** Thaila is currently in **beta**. Found a bug or have a workflow suggestion? Please open an issue using the [Bug Report](https://github.com/sahilverma-dev/thaila/issues/new?template=bug_report.yml) or [Feature Request](https://github.com/sahilverma-dev/thaila/issues/new?template=feature_request.yml) templates.

---

## Install (Beta)

### Option 1: Homebrew (Recommended)

```sh
brew install --cask sahilverma-dev/tap/thaila
```

To update later:

```sh
brew upgrade --cask thaila
```

### Option 2: Direct Download (DMG)

1. Grab the latest `Thaila-1.0.0-beta.3.dmg` from [GitHub Releases](https://github.com/sahilverma-dev/thaila/releases).
2. Open the DMG and drag **Thaila.app** into **Applications**.
3. Try opening **Thaila** once. Because Thaila is an independent open-source app and is not signed with a paid Apple Developer certificate, macOS Gatekeeper will block the first launch.
4. Open **System Settings → Privacy & Security**, scroll down to the **Security** section, click **Open Anyway** next to *"Thaila was blocked to protect your Mac"*, and confirm **Open**.
5. *(Optional Terminal alternative)* Remove the quarantine flag directly:

   ```sh
   xattr -dr com.apple.quarantine /Applications/Thaila.app
   ```

On first launch, a short onboarding guide lets you pick how the drop area appears and how long it stays visible.

---

## Features

- **Compact floating drop area** — A `196 × 196` pt borderless dark translucent squircle that floats above all apps and Spaces without stealing focus. Empty state shows a clean `"Drop files here"` prompt with a hover-revealed close button; expands smoothly to a `420 × 300` pt landscape browser with Grid/List modes, Sort menu, selection size metadata, and quick Reveal in Finder action.
- **Native Liquid Glass design** — Built with macOS 26+ `NSGlassEffectView` and SwiftUI `GlassEffectContainer` / `.glassEffect()` for luminous translucent surfaces, interactive glass controls, and smooth morphing transitions between compact and expanded views.
- **Smooth drag-from-A-to-B transfer** — Drop single files, folders, links, text snippets, pasted images, or images dragged directly from Safari/Chrome/Firefox into the box, switch to another app/window/Space, and drag single items or entire stacked groups straight out on the first click. By default (`Until Files Are Dragged Out`), transferred temporary items clear automatically and the box fades out once empty.
- **Flexible activation modes** — Configure when the drop area appears in **Settings → General → Drop Area Behavior**:
  - **Shake While Dragging** — Wiggle the cursor while dragging files to summon the box beside the pointer (permission-free, no Accessibility prompt).
  - **Automatically on File Drag** — Pops up as soon as you start dragging files, images, or links.
  - **Manual Only** — Open only from the menu bar bag icon or your global shortcut.
- **Configurable panel visibility** — Choose between **Until Files Are Dragged Out** *(default)*, **Keep Files After Dragging Out**, or **Always Visible**, plus an optional **Clear all files when closing drop area** toggle.
- **Temporary by default + saved custom shelves** — Regular dropped files stay in memory for your active session and are not saved across restarts. When you want to keep a collection long-term, save it via **Save as Custom Shelf…** and reopen it anytime from **Saved Shelves**.
- **Configurable data directory** — Choose any local or synced folder under **Settings → Data → Storage** (with safe migration of saved custom shelves and images) or reset to `~/Library/Application Support/Thaila`.
- **Automatic grouping, video & image thumbnails, and multi-select** — Multiple items group by type (Images, Documents, Videos, Folders, Links, Text, Audio, Archives, Files) with async background thumbnails for both images and videos (`AVAssetImageGenerator` + Quick Look fallback). Drag a whole group directly out, or click to expand into a grid with `⌘`-click, `⇧`-click, and `⌘A` multi-selection.
- **Built-in update checker** — Automatically checks GitHub Releases for newer versions under **Settings → General → Software Updates**, with direct DMG download, release notes, and one-click `brew upgrade --cask thaila` copy.
- **Native contextual action menu** — Click the top-right chevron button to access native macOS actions with real app and system icons:
  - **Open With** (default app + installed apps + Other…), **Show in Finder**, **Quick Look**
  - **AirDrop**, **Mail**, **Messages**, **Add to Photos**, **More** (additional system share extensions)
  - **Copy Thaila Link…** (tokenised, read-only local network HTTP share server supporting chunked file streaming and browseable folder listings), **Copy iCloud Link** (for iCloud Drive items)
  - **Add From Clipboard**, **Copy N Images** (dynamic count), **Copy to…**, **Move to…**, **All Actions**
  - **Sort By** (Name, Date Added, Kind, Size), **Clear Thaila**, **Dock Thaila to Edge**, **Customize**, **Settings…**
- **Customizable global shortcuts** — Dedicated editor under **Settings → Thaila Activation → Keyboard Shortcuts** with live key recording, macOS reserved-combo validation, conflict replacement, per-action reset, and immediate Carbon hot-key registration (no Accessibility permission required).

---

## Keyboard Shortcuts

Configure all global shortcuts in **Settings → Thaila Activation → Keyboard Shortcuts**:

| Action | Default Shortcut |
| --- | --- |
| Activate Thaila | `⌃⌥⌘A` |
| Open or Reveal Thaila | `⌃⌥⌘O` |
| Show or Hide Thaila | `⌃⌥⌘Space` |
| Expand Current File Collection | `⌃⌥⌘E` |
| Add Files from Clipboard | `⌃⌥⌘V` |
| Open Thaila Settings | `⌃⌥⌘,` |

**Local panel shortcuts** (when the floating panel is focused):
- `⌘V` — Add from clipboard
- `⌘A` — Select all items
- `⌘C` — Copy selected items
- `Space` — Quick Look preview
- `Return` — Open selected items
- `Delete` — Remove selected items
- `Escape` — Hide panel

---

## Requirements

- **macOS 26 (Tahoe) or later** (deployment target `26.0`)
- **Xcode 26 or later** to build from source
- Zero third-party dependencies

---

## Build from Source

```sh
git clone https://github.com/sahilverma-dev/thaila.git
cd thaila
open Thaila.xcodeproj
```

Select the **Thaila** scheme and press **⌘R**, or build via CLI:

```sh
xcodebuild -project Thaila.xcodeproj -scheme Thaila -configuration Debug build
```

### Packaging a DMG

**Local / ad-hoc DMG** (no Apple Developer account needed):

```sh
scripts/package.sh
# -> dist/Thaila-1.0.0.dmg
```

**Signed + Notarized DMG** (for Gatekeeper-free distribution):

```sh
xcrun notarytool store-credentials "thaila-notary" \
  --apple-id "you@example.com" \
  --team-id "YOURTEAMID" \
  --password "app-specific-password"

SIGN_IDENTITY="Developer ID Application: Your Name (YOURTEAMID)" \
DEVELOPMENT_TEAM="YOURTEAMID" \
NOTARY_PROFILE="thaila-notary" \
scripts/package.sh
```

---

## Project Structure

| Path | Responsibility |
| --- | --- |
| `Thaila/App/` | `main.swift`, `AppDelegate`, `HotKeyCenter` (Carbon global hot keys), `DragShakeDetector` (permission-free drag & shake detection), `StatusItemController` (menu bar bag icon & menu) |
| `Thaila/Models/` | `Shelf`, `ShelfItem`, `ShelfGrouping` (type grouping, sorting, async thumbnail cache) |
| `Thaila/Store/` | `ShelfStore` (ephemeral + custom saved shelves, migration, selection), `ThailaPreferences`, `ShortcutStore` (validation, conflicts, persistence) |
| `Thaila/Services/` | `ShelfActionService` (Open With, Finder, sharing, Photos, copy/move, custom shelves, iCloud links), `ThailaShareServer` (streaming local HTTP share server), `UpdateChecker` (GitHub Releases update checker) |
| `Thaila/Support/` | `AppPaths` (configurable storage folder resolution), `PasteboardReader` |
| `Thaila/Windows/` | `ThailaPanel`, `ShelfWindowController`, `ShelfDropContainerView`, `SettingsWindowController`, `OnboardingWindowController` |
| `Thaila/Views/` | `ShelfPanelView`, `ShelfEmptyView`, `ShelfPreviewTile`, `ShelfActionMenu`, `RowInteractionView` (`RowInteraction` & `GroupInteraction`), `SettingsView`, `ShortcutEditorView`, `OnboardingView`, `ControlViews` |

---

## Contributing & Feedback

Contributions, bug reports, and ideas are welcome:
- Report a bug: [Bug Report](https://github.com/sahilverma-dev/thaila/issues/new?template=bug_report.yml)
- Request a feature: [Feature Request](https://github.com/sahilverma-dev/thaila/issues/new?template=feature_request.yml)

---

## License

MIT © 2026 [Sahil Verma](https://github.com/sahilverma-dev). See [LICENSE](LICENSE).
