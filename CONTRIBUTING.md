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

## Build with an FSKit profile

The default build supports the library, transfers and offline catalogs. To connect a folder in place on macOS 26+, macOS must also authorize the [FSKit module entitlement](https://developer.apple.com/documentation/bundleresources/entitlements/com.apple.developer.fskit.fsmodule). An Apple Development certificate by itself is insufficient. Xcode rejects this capability for a free Personal Team.

Use Xcode 26+ with an eligible team and an Apple Development signing identity for that team. Inspect the target in [FolderPierFS.xcodeproj](FileSystemExtension/FolderPierFS.xcodeproj). For a fork, set a unique matching bundle identifier in the app, extensions and module lookup before provisioning. Set `FOLDERPIER_DEVELOPMENT_TEAM` to your team ID and `FOLDERPIER_SIGN_IDENTITY` to your local certificate fingerprint. Keep both out of version control.

With both variables set, `Scripts/build-app.sh` lets Xcode request or update signing assets for the extension with `-allowProvisioningUpdates`. This contacts Apple. The build stops if Xcode cannot supply an embedded profile or the team IDs differ. No distribution or notarization is performed.

Open the built app and enable FolderPier in **System Settings → General → Login Items & Extensions → By Category → File System Extensions**. Run the signed helper in that app with `finder-status`. A successful switch and an embedded profile are prerequisites. Run the opt-in test above to verify actual read and write access.

## Code map

- `FileSystemExtension` builds the optional FSKit module from Apple’s MIT-licensed passthrough sample.
- `Sources/PierCore` owns identity checks, managed folders, legacy shortcut checks, transfer recovery, offline metadata and the shared library.
- `Sources/FolderPier` owns SwiftUI, system events and localized presentation. Keep English, Turkish and European Portuguese keys aligned.
- `Sources/PierCLI` owns JSON parsing and serialization. Keep protocol 1 consumers working when adding commands.
- `FinderExtension` reads a separate status file through a folder the user selects. Test actual badge display separately from compiling the extension.
- `integrations/folderpier` documents the command contract for AI agents.

Include a regression test for behavior changes. For interface changes check both appearances, a small window, keyboard navigation and a longer translation. For changes to the illustrated overview, update `Scripts/DrawOverview.swift` and regenerate it with `swift Scripts/DrawOverview.swift`.
