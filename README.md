<p align="center">
  <img src="docs/FolderPier.png" width="108" alt="">
</p>

<h1 align="center">FolderPier</h1>
<p align="center">Keep large folders on external drives and open them from your Mac project.</p>

**0.1.0 · Source preview** · macOS 14+ · English, Türkçe, Português (Portugal)

FolderPier is a free native Mac utility for creating and checking folder links. It runs locally, with no account, analytics or cloud service. You can download the source, build the app and use it for free. This preview is available as source while work on a signed installer continues.

## One project, two drives

Imagine a video project with notes on your Mac and footage on a portable SSD.

```text
Projects/Studio/                  Mac
├── Notes/                        Mac
├── Footage  →  /Volumes/Studio SSD/Footage
└── Renders  →  /Volumes/Studio SSD/Renders
```

Open `Projects/Studio/Footage` and save a new clip there. The clip goes directly to the SSD. The entire folder is a standard macOS symbolic link, so it works even when FolderPier is closed.

## Build and run

Use a Mac with Xcode 16 or newer and the Swift 6 toolchain selected. Open Terminal in the downloaded source folder and run:

```sh
swift test
Scripts/build-app.sh
open .build/FolderPier.app
```

The build script creates an ad hoc signed app for your Mac. To keep it, copy `.build/FolderPier.app` to Applications. The package uses Apple frameworks and has no external package dependencies.

## Create a link

1. Drag the existing folder from your external drive into FolderPier or press **⌘N**.
2. Select the local project folder where the link should appear.
3. Review the name and the full link path. Choose **Create Link**.

The original files stay where they are. Edits and deletions inside the linked folder affect those originals. Choose a new name if your local project already contains a file or folder with that name.

## Manage your library

- **Find a folder.** Search by link name, path or drive. The menu bar shows up to ten shortcuts.
- **Check a drive.** FolderPier refreshes on launch, activation, wake and volume events. Press **⌘R** after manual changes in Finder.
- **Reconnect.** If the drive is offline, the library retains its entry. Connect the original drive at its previous path to use it again.
- **Repair.** Recreate a missing link when both original folders still match. FolderPier refuses to overwrite an existing item.
- **Forget.** Remove a record from FolderPier. The link stays in Finder. To track it again, select the same source, location and name. To remove the link itself, move just the link entry in its parent folder to the Trash.

## Scope and privacy

This preview supports local volumes with persistent identifiers. It checks the drive and folder identities before opening a link from the app. A standard symlink follows a path. Finder and other apps can follow it to a different drive if that drive takes over the same path. Give drives unique names and check any mismatch before writing. Drive status appears inside FolderPier.

The local library in `~/Library/Application Support/FolderPier/links.json` contains folder paths, link names, drive names and identifiers. FolderPier does not index file contents. Moving existing data, offline file search, network storage and Finder badges are on the [roadmap](docs/ROADMAP.md).

## Languages

**Türkçe** · Harici diskteki klasörü FolderPier’a sürükle. Bağlantının görüneceği proje klasörünü seç, adı kontrol et ve **Bağlantı oluştur** düğmesine bas. Bu önizleme mevcut klasörleri bağlar. Yeni dosyalar doğrudan kaynak klasöre yazılır.

**Português** · Arraste a pasta do disco externo para o FolderPier. Escolha a pasta do projeto onde quer ver a ligação, confirme o nome e selecione **Criar ligação**. Os novos ficheiros são guardados diretamente na pasta original.

The interface follows your macOS language preferences. To translate it, copy `Sources/FolderPier/Resources/en.lproj` to the new locale, translate the values and run `swift test`.

## Verification

The default tests work in isolated temporary folders. Two integration checks are opt-in. The first uses two temporary APFS disk images. The second requires a writable external disk and creates its own temporary replacement directory. Both clean up their own fixtures.

```sh
FOLDERPIER_TEST_IMAGES=1 swift test --filter VolumeLifecycleTests
FOLDERPIER_TEST_VOLUME="/Volumes/Your Drive" swift test --filter testExternalVolumeWrites
```

[Release plan](docs/ROADMAP.md) · [Work index](docs/WORK_INDEX.md)
