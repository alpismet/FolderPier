# Release readiness

[Home](../README.md) · [Guide](GUIDE.md) · [Contributing](../CONTRIBUTING.md)

FolderPier 1.0 is available as source for local builds. The distribution checklist below tracks what still needs hardware, system approval or signing.

| Milestone | Implemented in source |
| --- | --- |
| 0.1 · Folder links | Native library, drag and drop, volume and folder identity checks, open, reveal, repair, menu bar and drive events |
| 0.2 · Move and return | APFS staging, manifest verification, plan matching, exclusive publication, atomic local exchange, retained original and recovery journal |
| 0.3 · Offline use | Opt-in bounded catalogs, offline search, immediate-child collections, ownership checks and event-driven comparisons |
| 1.0 · Integration | English, Turkish and European Portuguese, optional Finder Sync extension, 20 JSON operations, agent skill and MIT source distribution |

## Verified during development

- Apple silicon release tests ran with a physical secondary APFS volume and two disposable disk images. The scenarios cover a cross-volume round trip with metadata, reconnection, another drive at the same path, offline search and collection behavior.
- Recovery tests exercise interrupted copying, a collision before publication, a restart after an exchange, both sides of undo and a simulated completed backup disposal. Other checks cover cancellation, capacity rejection, edited copies, library migration and translations.
- The packaged CLI ran in an isolated library. Tests cover its JSON contract, previews, changed plans, collections, transfers, saved search and Finder status export.
- The local app, helper and embedded extension passed ad hoc signature checks. Turkish keyboard navigation was checked on the welcome screen and in the three creation sheets. A separate Intel build compiled the app and CLI, and the extension passed type checking for Intel.

## Before distributing a stable installer

- Exercise Finder badge display, menu actions, security-scoped folder access and conflicts with other Finder extensions on target systems.
- Run the hardware matrix on Intel and Apple silicon across supported macOS versions. Check VoiceOver, keyboard-only navigation, long translations, right-to-left layouts and light and dark appearances.
- Stress large projects, full media, concurrent editors, permissions changes, sleep and abrupt power loss. Verify actual Trash recovery on a disposable account.
- Sign with a valid Developer ID, notarize and staple the installer, verify Gatekeeper on a clean Mac and publish checksums with the binary.

## Boundaries

FolderPier uses ordinary macOS symbolic links. The app can verify identities before its own operations. Preventing an arbitrary app from following a reused mount path would require an intermediary filesystem or control over mounting. That would change how links work when FolderPier is closed. This release keeps regular symlinks and documents the risk. Separate qualification is needed for network shares and cloud sync providers.
