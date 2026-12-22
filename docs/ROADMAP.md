# Road to 1.0

FolderPier lets a project span multiple drives. A project folder on the Mac can contain ordinary local folders and links to folders on other disks. The project keeps its structure when a drive is disconnected.

## 0.1 · Direct folder links

- Choose an existing folder and a parent directory for its link. Preview both paths before creating anything. Keep one directory link for each project folder so new children follow the same route.
- Keep a local library of names, paths and volume identities. Represent availability in text as well as color. Refresh on launch, system volume events, activation and manual request.
- Make existing entries, changed targets, disconnected drives and lost access distinct. Recreate missing links only after an explicit request. Preserve foreign entries and offline records.
- Build a keyboard-accessible Mac window and menu bar controls, test light and dark appearances, and ship English and Turkish with a translation parity check.
- Gate the preview on isolated filesystem tests, a clean build and a packaged app smoke test. Describe remaining risks in the README.

## 0.2 · Safe relocation and return

- Add explicit Move to Drive and Bring Back actions with a preflight for free space, read-only media, file packages, extended attributes, ACLs, hard links and cycles. Reject unsupported cases before copying.
- Stage a copy on the destination. Detect source edits during copying, compare complete manifests and file contents, and recheck identity at commit. Use a recoverable journal and exclusive renames. Retain the original for rollback until the user confirms the result.
- Test cancellation, full volumes, sleep, termination at each transition, concurrent changes and power loss. Every restart must offer a deterministic recovery path with at least one verified copy.

## 0.3 · Offline browsing and managed collections

- Offer an opt-in, per-folder filename index with a last-seen timestamp, local search, a clear-index action and an explicit space budget. Never index through a nested symlink or volume boundary.
- Add a separate mode for projecting immediate children into another folder. Track ownership per link. Reconcile using FSEvents and a complete rescan after missed events. An unavailable source must never be treated as an empty directory.
- Test renamed paths, stale permissions, unplug and replug, duplicate volume labels and interrupted scans with large libraries. Evaluate a guarded mount mechanism for wrong-volume protection while the app is closed.

## 1.0 · Distribution and integration

- Validate Finder badges and context actions on supported macOS versions. Keep a complete in-app status view for systems where Finder chooses how to show badges.
- Test APFS and external media on Apple silicon and Intel, including VoiceOver, keyboard-only operation, long translations and right-to-left layouts. Qualify network mounts and sync clients separately.
- Require device-level reconnect, recovery and migration tests, release notes, checksums, a Developer ID signature, notarization and Gatekeeper verification before a stable binary release.
