# Working with FolderPier

[Home](../README.md) · [Automation](AUTOMATION.md) · [Release readiness](ROADMAP.md)

## A project with three folders

Suppose `Studio` contains Notes, Footage and Renders. Keep Notes on the Mac. Put Footage and Renders on an SSD, either as existing folders or through **Move to Drive**. The project keeps the same names.

```text
Studio/
├── Notes/        on the Mac
├── Footage   →   /Volumes/Studio SSD/Footage
└── Renders   →   /Volumes/Studio SSD/Renders
```

Press **⌘N → Show an existing folder here**. Choose Footage on the SSD, then Studio as its parent. The name must be free. Existing folders are never merged. For the other direction, use **Move and store here**.

**Finder setup** requires macOS 26+, a build with the macOS 26+ SDK and a permitted FolderPier FSKit extension. Check System Settings → General → Login Items & Extensions → By Category → File System Extensions. Enable FolderPier only if you trust the build. The switch can be on even when macOS cannot launch the module. Check `folderpier finder-status` and follow the [profile instructions](../CONTRIBUTING.md#build-with-an-fskit-profile) for `profileRequired`. A separate Finder Sync badge extension cannot provide file access.

When disconnected the project path is a reserved, empty, read-only directory. **Open original** opens the actual disk folder. **Files** shows names and sizes in FolderPier. If you choose to prepare without the extension, use **Connect in Finder** later. With FSKit active the app requests a non-browsable mount. Finder controls the icon, eject control and sidebar. The exact appearance remains unverified. Test with disposable data first.

Changes in a connected folder affect the original. To remove an entry, disconnect and choose **Remove from project**. FolderPier removes only its verified empty directory. For an older shortcut, choose **Move shortcut to Trash** to remove the shortcut and record, or **Forget record only** to keep the shortcut. Both choices leave the source untouched.

### When a drive disappears

Close open files and disconnect in FolderPier before ejecting through macOS. The app dims unavailable folders and keeps their names and drive information. Reconnect at the same path and press **⌘R** if needed. If a folder moved, permissions changed or a different drive took the name, inspect both paths before proceeding.

The app checks the volume UUID and directory identity. Other apps can follow standard symbolic links directly, including when a different disk takes the same path. Give disks distinct names. If a disk is renamed, reconnect it under the original name or create a fresh link at an unused path after verifying the files.

## Expandable folders in Finder

The separate image workflow can present a dedicated disk image at an unused folder path. Use this when you want Finder list view to expand the same row both online and offline. Each managed folder needs its own user-owned, unencrypted, single-volume APFS `.sparseimage`. You can store several images on one physical drive. Existing symbolic links and ordinary folders are never converted automatically.

1. Start with a test project and a spare image. For example, this command creates an empty image in your home folder. To store the data on an SSD, create the image there instead. Keep a separate backup.

   ```sh
   hdiutil create -size 1g -type SPARSE -fs APFS -volname Work "$HOME/Work.sparseimage"
   ```

2. Leave the image unmounted. Select **Add Image Folder** in FolderPier, choose the image and a local project directory, and enter an unused name such as `Footage`. Review the paths. **Create Folder** briefly attaches the image read-only to catalog its visible names.
3. Choose **Connect**. Expand the green folder in Finder using list view (⌘2). Save a test file inside. Reads and writes go straight to the mounted image. FolderPier writes a custom volume icon. The chain indicates connection status and does not imply a second copy.
4. To display the backing drive, open the folder's **…** menu and turn on **Show source drive as a Finder tag**. In Finder, secondary-click a column heading and enable **Tags**. Only the root gets the tag. Widen the column if the name is clipped.
5. Close files and choose **Disconnect** in FolderPier before ejecting the physical drive. The icon dims. Expand the same row to browse a read-only tree. Double-click a reference to see the last recorded size and required drive. Reconnect that drive at its original path and select **Connect** to work on the originals.

### Preview limits

- Finder controls the sidebar, eject buttons, icon caching and the Kind column. FolderPier requests a non-browsable mount and verifies the mount flag. The connected folder is still an APFS volume. If a previously visible image remains in Locations, use **Remove from Sidebar** on that entry. Opening a disk image directly can mount it elsewhere.
- The catalog stores names and sizes locally in `.folderpieritem` documents. Finder can show that suffix and the small document size. Enabling hidden files can expose system and icon files. FolderPier leaves global Finder preferences alone.
- The catalog scan has an 8 MiB metadata budget. It skips hidden entries, symbolic links, other volumes and package contents. Unrepresentable names, conflicting entries and a busy volume can prevent a new catalog or a clean disconnect. Do not edit the offline tree. Unexpected local content blocks a connection.
- If a drive disappears unexpectedly, only the previous catalog may be available. Never rely on a forced unplug. Reconnecting is explicit. **Forget** works while disconnected and leaves the image and references in place. The references will no longer open through the library.

## Move an existing folder

1. Back up the project separately and close editors and sync tools writing to it.
2. Choose **Move to Drive** with **⇧⌘M**. Pick a regular folder you own and an existing destination parent on writable local APFS. The new folder will have the original name.
3. Review the paths, size and item count. FolderPier checks the estimated space and rejects incompatible trees. Applying a changed plan requires a fresh review.
4. FolderPier copies into a temporary directory, compares file hashes, names, permissions and portable extended attributes, then publishes the copy and exchanges the project directory with a reserved directory. The system can regenerate `com.apple.macl` and `com.apple.provenance` so their values are excluded from equality checks. The retained original sits beside the project directory under `.folderpier-<transfer ID>`.
5. Open **Review Transfer**. Save the retained path and inspect the destination directly before connecting in Finder. Editing either copy may disable undo and backup disposal. Choose one outcome below.

| Decision | Consequence |
| --- | --- |
| Keep Both | Closes review and leaves both copies on disk. The hidden original still takes space. Use **⇧⌘G** in Finder with the saved path to locate it. |
| Undo Transfer | Restores the previous layout after verifying both copies. The additional copy remains on disk. |
| Move Backup to Trash | Available for an outward move. Verifies both copies again, then asks macOS to trash the retained original. Emptying the Trash is a separate decision. |

**Bring Back** is in the link's actions menu. It copies into the project, replaces the disconnected project location with the verified files and leaves the drive copy intact. Undoing a return restores the previous project location and leaves the new local copy at the staging path. Finish the current review before starting a new transfer.

### Supported data

Links require local volumes with persistent identifiers. Transfers require writable APFS volumes on both sides. The transfer path is for ordinary files and directories. Nested symbolic links, hard-linked files, other mounted volumes, packages, special files, unsupported permissions or ACLs, large extended attributes and inaccessible items can prevent a move. Keep live databases, app libraries and cloud-managed placeholders out of a transfer. Space checks are estimates. Copying and verification can read a large project several times.

## Recover a transfer

After an interruption, reopen the app and choose **Review Transfer**, or run `folderpier review`. Record the reported paths before closing the review. Reconnect the original drives. Leave partial files, backups and the library in place.

| Journal phase | Next step |
| --- | --- |
| `copying` | The project path has not switched. Review the exact staging path. **Trash incomplete copy** rechecks the original, copy identity, paths and bytes. **Keep files and close** leaves files in place and releases the journal. |
| `prepared` | **Resume** rechecks the verified copy or completes the journal after an exchange. Discarding a verified copy or closing the record is allowed only before the exchange. A copy may already be visible at the destination. |
| `review` | Check where the project opens and choose an outcome from the table above. |
| `undoing` | **Resume** completes the rollback. If the exchange has yet to happen and verification fails, **Keep Both** can close the review. |
| `recycling` | Inspect the retained path and Trash. **Resume** retries the previously chosen disposal. **Keep Both** stops further disposal attempts. |

If verification reports a change, preserve both copies and compare them independently. A closed record can leave a hidden staging directory or link beside a project. Use **⇧⌘.** to inspect hidden items in Finder. Avoid deleting anything by name alone. Recovery from interrupted process writes has tests. Sudden hardware failure and power loss still require independent backups.

## Offline catalog

Choose **Offline Catalog** from a link's menu and capture while connected. The timestamp identifies the snapshot. Search matches partial paths. A capture skips hidden items and symbolic links, stays on the same volume and avoids descending into packages. Each link gets up to 8 MiB of metadata. If a refresh exceeds the limit, the previous capture remains. Clear the catalog to remove it.

## Legacy collections

Older collections remain visible. A scan checks existing shortcuts for conflicts. FolderPier no longer creates, replaces or deletes collection items. Forgetting a collection stops tracking its entries.

## Finder badges

This optional integration is experimental. The app works independently of it.

1. Open FolderPier and choose **Folder actions → Show Finder Setup Folder**. This creates a separate status folder. The equivalent command is `folderpier --apply finder`.
2. If macOS offers FolderPier under Finder extensions in System Settings, enable it. In Finder, use **Customize Toolbar** to add the FolderPier item if needed.
3. Choose **Connect Status Folder** from that item. Select the `Finder` folder shown in step one. The extension requests read-only access. Select **Disconnect Status Folder** to remove its saved access.
4. Check a registered folder in Finder. **Copy Original Path** uses the last published record. Keep the app open for drive updates.

The extension depends on macOS accepting the local build. Finder decides which badges to show. The projection can be stale when the app is closed. Verify current state in FolderPier or with `folderpier status` before saving.

## What is stored locally

Under `~/Library/Application Support/FolderPier/`, `links.json` stores the library, volume and folder identities, collections and any pending transfer. Back up the library before upgrading. The app reads versions 1 through 4. Managed directories and their transfers require version 4. Keep the app and CLI on the same build. Older releases cannot open version 4.

Optional `.index` files store paths, sizes, dates and item types. The optional `Finder/folderpier-status.json` stores paths and last reported states. Disconnecting the extension drops its access bookmark. The app keeps refreshing the local projection while that directory exists. The app uses local file APIs. An external AI service may have its own data handling, so inspect what you share with it.
