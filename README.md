# EighthPage

Offline-first, native WGA-compliant screenwriting studio by **Eighth Tech** for Linux, Windows x64, and macOS Universal — built in Flutter with native desktop integration.

[![EighthPage | AlternativeTo](https://alternativeto.net/static/badges/badge-compact-dark.svg)](https://alternativeto.net/software/eighthpage/about/?utm_source=badge&utm_medium=referral)

- **Website:** [www.eighthpage.app](https://www.eighthpage.app)
- **Downloads & Checksums:** [www.eighthpage.app/download](https://www.eighthpage.app/download) • [GitHub Releases](https://github.com/bravinevans/EighthPage/releases/latest)
- **Changelog:** [www.eighthpage.app/changelog](https://www.eighthpage.app/changelog)
- **Format Interoperability:** Plain-text Fountain 1.1 and Final Draft (`.fdx`) compatible with **EighthPage** on Android.
- **Linux Binary / Package:** `eighthpage` (AppImage, `.deb`, `.rpm`, Arch `.pkg.tar.zst`; replaces `draftline-desktop` and `draftline`).

## Core Features

- Virtualized screenplay canvas with inline Fountain highlighting, Typewriter Scroll (`Ctrl+T`), smart mid-line `Enter` splitting, Dual Dialogue (`Ctrl+D`), BeatBoard, Scene Navigator, live Find & Replace (`Ctrl+F` / `Ctrl+H`), and undo/redo with focus restoration.
- US Letter (55 lines/page) and A4 (58 lines/page) WGA pagination with locked A-pages (`1A`, `1B`, `2`), orphan `(CONT'D)` guards, and embedded Courier Prime PDF export.
- Round-trip `.fountain` and Final Draft `.fdx` support plus pure-Dart Word (`.docx`) and shooting-script PDF 1.5/1.6+ import (no `pdftotext` required).
- 15-color Hollywood revision tracking with line-level `*` marks and collated revised-page PDF export, local draft snapshots with block-level diffing, RFC 4180 CSV exports (Scene Breakdown, Cast Summary, Location Summary), and live Script Health auditing.
- Offline Ed25519 perpetual licensing verification (no runtime network checks) with a non-locking 30-day evaluation dialog.

## Building & Testing

```bash
flutter pub get
dart analyze --fatal-infos --fatal-warnings
flutter test
flutter build linux --release --dart-define=APP_VERSION=1.0.0
```
