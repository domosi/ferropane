# FerroPane

[![Build & Publish macOS Release](https://github.com/domosi/ferropane/actions/workflows/release.yml/badge.svg)](https://github.com/domosi/ferropane/actions/workflows/release.yml)
[![Latest Release](https://img.shields.io/github/v/release/domosi/ferropane?include_prereleases&label=Download%20macOS%20App)](https://github.com/domosi/ferropane/releases)

**FerroPane** is a high-speed, Total Commander-inspired dual-pane file manager for macOS built on a **Rust systems core (`cdylib`)** and a **pluggable 120Hz Flutter Desktop frontend** (supporting both **macOS Desktop UI** and **Material 3 UI**).

---

## Download (No Build Required — Apple Notarized)

Grab the signed & Apple-notarized macOS Apple Silicon (`M1` / `M2` / `M3` / `M4`) app directly from [**GitHub Releases**](https://github.com/domosi/ferropane/releases):

* **[Download `FerroPane-macos-arm64.pkg`](https://github.com/domosi/ferropane/releases/latest/download/FerroPane-macos-arm64.pkg)** — Guided macOS Wizard Installer (installs `/Applications/FerroPane.app` + optional `ferropane` CLI launcher).
* **[Download `FerroPane-macos-arm64.dmg`](https://github.com/domosi/ferropane/releases/latest/download/FerroPane-macos-arm64.dmg)** — Open the `.dmg` and drag `FerroPane.app` into `Applications`.
* **[Download `FerroPane-macos-arm64.zip`](https://github.com/domosi/ferropane/releases/latest/download/FerroPane-macos-arm64.zip)** — Portable `.app` bundle archive.

---

## Architecture Highlights

* **Zero-GC Rust Directory Engine (`rust/src/pane.rs`):** Holds directory buffers, natural collation sorting (`file2` < `file10`, directories-first), selection bitsets, and quick-filters in native Rust memory, serving only visible viewport slices synchronously over `dart:ffi`.
* **Native macOS APFS File Operations (`rust/src/ops.rs`):**
  * `F5 Copy`: Uses macOS APFS Copy-on-Write (`libc::clonefile(2)`) with `libc::copyfile(3)` fallback to preserve extended attributes (`xattr`), Finder metadata, and ACLs.
  * `F6 Move / Rename`: Atomic rename with cross-volume fallback.
  * `F7 MkDir`: Create directory (including nested paths).
  * `F8 Trash` / `Shift+F8 Delete`: Native macOS Trash (`NSFileManager.trashItem` via `trash`) or permanent POSIX removal.
* **Native macOS & Dual-Pane Drag-and-Drop (`MainFlutterWindow.swift` + `drag_drop_widgets.dart`):**
  * Drag single files/folders or multi-selections across panes, directly onto subfolder rows, `..` parent rows, inactive folder tabs, or path breadcrumbs (`⌥ Option` to Copy/Duplicate, `⌘ Command` to Move).
  * Full AppKit `NSDraggingSource` & `NSDraggingDestination` integration for dragging files out from FerroPane into Finder, Desktop, Dock Trash, Terminal, Editors, Browsers, or Mail/Slack — and dropping external files directly into FerroPane.
* **Remote VFS & macOS Keychain (`rust/src/vfs.rs` + `MainFlutterWindow.swift`):**
  * Built-in `SFTP`, `FTP` / `FTPS` (explicit TLS), `SMB` (native macOS `NetFS.framework`), `S3` (AWS SigV4 / R2 / MinIO), and `WebDAV` (`⌘K`), plus auto-discovered macOS CloudStorage drives (`iCloud Drive`, `Google Drive`, `Dropbox`, `OneDrive`).
  * Passwords and keys are isolated in **macOS Keychain (`Security.framework`)** — never written to `session.json` — with automatic `F4` remote file edit watching and background upload.
* **Archive VFS & Packing (`rust/src/archive.rs`):**
  * Browse inside `.zip`, `.7z`, `.tar`, `.tar.gz`/`.tgz`, `.tar.bz2`, and `.tar.xz` archives directly as virtual directories, or pack (`⌥F5`) and unpack (`⌥F9`) selections asynchronously.
* **Memory-Mapped `F3` Lister, `⌃Q` Quick View & `⇧⌘D` Content Diff (`rust/src/lister.rs`, `rust/src/diff.rs`):**
  * Opens multi-gigabyte files in `< 1 ms` via `memmap2::Mmap` with regex/case-insensitive search (`F3` / `⇧F3`), inline opposite-pane Quick View (`⌃Q`), and side-by-side LCS Text / 16-byte Binary Hex diffing (`⇧⌘D`).
* **Recursive Folder Deep Compare & Asymmetric Synchronize (`rust/src/compare.rs`):**
  * Press **Compare** (or `Commands → Folder Deep Compare & Sync…`) to compare Left and Right trees with asymmetric direction filters (`→`, `≠`, `←`, `=`), per-row action toggles, and optional 64 KB byte-by-byte content verification.
* **Native macOS Menu Bar & Customizable Grouped Quick Toolbar (`native_menu_bar.dart`, `grouped_quick_toolbar.dart`):**
  * Full native macOS `NSMenu` hierarchy (`FerroPane`, `File`, `Select`, `Commands`, `Remote`, `View`) with live state checkmarks and saved remote profiles.
  * Segmented semantic toolbar clusters (`Navigate`, `Find & Select`, `Compare & Sync`, `Files, Archive & Tools`, `View & Panels`) with split `▾` popovers and a user-configurable **`Pins` (`⌥⌘T`)** customizer persisted in `~/.config/ferropane/session.json`.
* **Native macOS LaunchServices ("Open With…"), Permissions & Checksums:**
  * Queries `NSWorkspace.shared.urlsForApplications(toOpen:)` for numbered app palettes (`⇧Enter` / `⌘O`), context menus, and per-extension `F4` editors, plus native Quick Look (`⌘Y`).
  * Built-in POSIX `chmod` / mtime / macOS Quarantine inspector (`⌘I`) and streaming `CRC32` / `MD5` / `SHA-1` / `SHA-256` checksum generator & `.sha256` verifier (`⇧⌘K`).
* **Dual Pluggable UI Engines & 12 Semantic Themes:**
  * Switchable between **macOS Desktop UI (`CupertinoApp`)** and **Material 3 UI (`MaterialApp`)**, with 12 semantic color themes.

---

## Keyboard Shortcuts

| Shortcut | Action |
| :--- | :--- |
| `Tab` | Switch active pane (Left $\leftrightarrow$ Right) |
| `↑` / `↓` / `PgUp` / `PgDn` / `Home` / `End` | Navigate file list |
| `Enter` | Enter directory or open file with default macOS app |
| `⇧Enter` or `⌘O` | Open **"Open With…"** numbered app palette (`1`–`9`) |
| `Backspace` | Navigate to parent directory (`..`) |
| `⌘Click` / `⇧Click` | Toggle individual file/folder selection / Select contiguous range |
| `Right-Button Drag` | Total Commander sweep-selection across files & folders |
| `Space` / `⇧Space` / `Insert` | Toggle selection (& calc folder size on `Space`, advance on `⇧Space`/`Insert`) |
| `⇧↑` / `⇧↓` / `⇧PgUp` / `⇧PgDn` / `⇧Home` / `⇧End` | Extend or contract contiguous selection range |
| `⌘A` / `⇧⌘A` | Select all files & folders / Clear selection |
| `*` / `+` / `-` | Invert selection (`⌥*` files only) / Select by pattern (`+`) / Unselect by pattern (`-`) |
| `a`–`z` / `0`–`9` | **Type-Ahead Prefix Jump & Inline Letter Highlighting** (`Ctrl+N`/`Ctrl+P` to cycle matches) |
| `/` or `⇧⌘F` | Toggle inline Quick Filter bar (or filter to active Type-Ahead letters) |
| `⌘F` or `Option+F7` | Open **Recursive Find Files & Content Search** modal (`rust/src/search.rs`) |
| `⌘G` | Go to directory path |
| `⌘B` / `Ctrl+D` | Open **★ Directory Hotlist** (Dual-Pane `L+R` Workspace Pairs, groups & `1`–`9` jump) |
| `⌘K` | Open **Remote VFS Connection Manager** (`SFTP` / `FTP` / `FTPS` / `SMB` / `S3` / `WebDAV`) |
| `⌥⌘T` | Customize **Quick Toolbar Section (`Pins`)** |
| `⌘T` / `⌘W` | New folder tab / Close active tab |
| `⌘.` / `⌘⇧.` | Toggle hidden dotfiles (`.*`) |
| `⌃Q` / `⌃B` | Toggle **Quick View** panel / Toggle **Flat Branch View** |
| `⌃;` | Focus bottom interactive **Shell Command Prompt** |
| `⌘Y` / `Option+Space` | Toggle native macOS Quick Look (`QLPreviewPanel`) |
| `⇧⌘D` | **Compare Two Files by Content** (LCS Text / Binary Hex) |
| `⌘I` / `⇧⌘K` | **Permissions, `chmod` & Quarantine** / **CRC32, MD5, SHA-1, SHA-256 Checksums** |
| `⌥F5` / `⌥F9` | **Pack** selected items / **Unpack** archive (`.zip`, `.7z`, `.tar.gz`, `.tar.xz`) |
| `F2` / `⇧F6` | In-place rename focused file or folder |
| `F3` / `⌘3` | Open built-in `mmap` Lister (`1`: Text, `3`: Hex, `⌘F`: Search) |
| `F4` / `⇧F4` | Edit file in configured editor (`F4`) / Create new empty file (`⇧F4`) |
| `F5` / `F6` / `F7` / `F8` | Copy (`clonefile`) / Move / Create directory / Move to Trash (`⇧F8` permanent) |
| `⌘U` / `=` | Swap Left $\leftrightarrow$ Right panes / Sync opposite pane to active folder |

---

## Building & Running on macOS

### Prerequisites
* **Rust** (`rustup` stable `aarch64-apple-darwin`)
* **Flutter** (`3.40+` stable)
* **Apple Command Line Tools** (`xcode-select --install`) — *Full `Xcode.app` is not required when using `./scripts/run_macos_no_xcode.sh`.*

### Build & Install `/Applications/FerroPane.app`
```zsh
./scripts/run_macos_no_xcode.sh
```

### Build macOS Installers (`.pkg`, `.dmg`, `.zip` + `SHA256SUMS.txt`)
```zsh
./scripts/build_installer.sh
# Or skip Apple Notary Service for offline local builds:
./scripts/build_installer.sh --skip-notarize
```

### Running Tests
```zsh
# Rust core unit tests
cd rust && cargo test

# Flutter + Rust FFI integration tests
flutter analyze && flutter test
```

---

## License
MIT
