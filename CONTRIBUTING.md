# Contributing to FolderPier

Start with a small, reproducible example on disposable folders. For a transfer or collection change, describe how it behaves when the source disappears, the destination is occupied or another process edits the tree. Never include a real library file or identifying paths in a public issue.

## Local checks

Use a Mac with Swift 6. The default tests use temporary folders and skip tests that require additional volumes. Run the package build from the repository root before testing the CLI.

```sh
swift test -c release
Scripts/build-app.sh
python3 Scripts/test-cli.py
codesign --verify --strict --deep .build/FolderPier.app
```

Optional tests create and detach disposable APFS images, or write a temporary folder on a second writable APFS volume you specifically choose. Use a test drive.

```sh
FOLDERPIER_TEST_IMAGES=1 swift test -c release
FOLDERPIER_TEST_VOLUME="/Volumes/Test SSD" swift test -c release
```

For an end-to-end file system test, install the current local build and enable its file system extension in System Settings on macOS 26+. Run `FOLDERPIER_TEST_FSKIT=1 python3 Scripts/test-cli.py` to check a disposable folder through mount, file creation, disconnect and removal. The normal CLI suite skips this case. No test approves an extension or changes Finder settings.

## Code map

- `FileSystemExtension` builds the optional FSKit module from Apple’s MIT-licensed passthrough sample.
- `Sources/PierCore` owns identity checks, managed folders, legacy shortcut checks, transfer recovery, offline metadata and the shared library.
- `Sources/FolderPier` owns SwiftUI, system events and localized presentation. Keep English, Turkish and European Portuguese keys aligned.
- `Sources/PierCLI` owns JSON parsing and serialization. Keep protocol 1 consumers working when adding commands.
- `FinderExtension` reads a separate status file through a folder the user selects. Test actual badge display separately from compiling the extension.
- `integrations/folderpier` documents the command contract for AI agents.

Include a regression test for behavior changes. For interface changes check both appearances, a small window, keyboard navigation and a longer translation. For changes to the illustrated overview, update `Scripts/DrawOverview.swift` and regenerate it with `swift Scripts/DrawOverview.swift`.
