<p align="center">
  <img src="docs/Overview.png" width="100%" alt="FolderPier. The Studio project keeps Notes on the Mac and links Footage and Renders to Studio SSD.">
</p>

<p align="center">
  <strong>macOS 14+</strong> &nbsp; · &nbsp; Swift 6 &nbsp; · &nbsp;
  <a href="LICENSE">MIT</a> &nbsp; · &nbsp;
  <a href="docs/README.tr.md">Türkçe</a> &nbsp; · &nbsp;
  <a href="docs/README.pt-PT.md">Português</a>
</p>

<p align="center">
  <a href="#get-started">Get started</a> &nbsp; / &nbsp;
  <a href="docs/GUIDE.md">User guide</a> &nbsp; / &nbsp;
  <a href="docs/AUTOMATION.md">CLI and AI agents</a> &nbsp; / &nbsp;
  <a href="docs/GUIDE.md#recover-a-transfer">Recovery</a> &nbsp; / &nbsp;
  <a href="https://github.com/alpismet/FolderPier/releases">Releases</a>
</p>

**FolderPier keeps your project paths in place when the files live on another drive.** Open `Studio/Footage` as usual. Save a new clip there and it goes straight to the SSD. Leave the drive at home and FolderPier dims the folder, shows which drive you need and lets you search a saved list of filenames.

FolderPier runs locally. The SwiftUI app and the command-line tool use the same library. Standard folder links keep working when the app is closed and the drive is connected.

## Choose a workflow

| Starting point | Action | Result |
| --- | --- | --- |
| You want to expand a folder in Finder even when disconnected | [**Add Image Folder**](docs/GUIDE.md#expandable-folders-in-finder) · Preview | A dedicated APFS image opens at a new project path. A dimmed, read-only tree of names remains after disconnecting. |
| Your footage lives on the SSD | **Link Folder** · ⌘N | One link in the project routes reads and writes to the original folder. |
| Your project has outgrown the Mac | **Move to Drive** · ⇧⌘M | A verified copy goes to the drive. The project path becomes a link. You review the retained original. |
| You want to work away from the drive | **Bring Back** | A local copy replaces the link. The drive copy stays in place. |
| You need to find a clip while traveling | **Offline Catalog** | Search names, sizes and dates from the last capture. Opening the file still requires the drive. |
| Different folders share a destination | **Link Contents** · ⇧⌘L | Visible children get separate links. Files created directly in the destination stay local to it. |

> [!IMPORTANT]
> Changes made through a link affect the original files. Keep an independent backup. Closing a move with **Keep Both** retains the original and uses space on both drives. Read the [transfer guide](docs/GUIDE.md#move-an-existing-folder) before relocating a project.

## Get started

This is a **source release**. Build a local copy with macOS 14 or later and Apple developer tools providing Swift 6. The build uses Apple frameworks and has no external package dependencies.

```sh
git clone --branch codex/finder-image-folders https://github.com/alpismet/FolderPier.git
cd FolderPier
Scripts/build-app.sh
open .build/FolderPier.app
```

Copy `.build/FolderPier.app` to your Applications folder to keep it. The script signs the package ad hoc for local use. A notarized installer is pending.

**Try a link first.** Pick a test folder on a mounted drive. Drag it into FolderPier, select your project as the parent, give the link an unused name and choose **Create Link**. Save a test file through the project path and check the drive. Eject it normally, then reconnect it to watch the library update.

## Use it from code

The bundled `folderpier` executable has 22 discoverable JSON operations. Read status, connect an image, plan a move, search a saved catalog or manage links from a script or a local AI agent. The Mac app can be closed.

```sh
fp="$PWD/.build/FolderPier.app/Contents/Helpers/folderpier"
"$fp" help
"$fp" list
"$fp" review
```

Commands that change state preview by default. Transfers also require the plan ID from a matching preview. See the [complete command reference](docs/AUTOMATION.md) and [portable agent skill](integrations/folderpier/SKILL.md).

## What happens when a drive goes offline?

**Image folders** use a green chain on the folder icon when connected. Choose **Disconnect** in FolderPier before ejecting the physical drive. The gray folder then opens to the last captured names. Double-click a reference to see its saved size and which disk to connect. The optional source drive tag appears on the managed folder alone. [Read the preview limitations](docs/GUIDE.md#expandable-folders-in-finder) before trying this with your own files.

**Standard links** retain their existing behavior.

The link stays in the project. FolderPier checks the volume and directory identities, then shows the current status in its window and menu bar. The optional [Finder extension](docs/GUIDE.md#finder-badges) can display the last published status. Finder controls badge visibility and icon appearance.

A symbolic link follows its stored path. Another drive mounted at that same path could receive writes from Finder or a third-party app. Give your drives distinct names and resolve any mismatch before saving.

## Project

- [Build, test and contribute](CONTRIBUTING.md) · [Release readiness](docs/ROADMAP.md)
- [Privacy and local files](docs/GUIDE.md#what-is-stored-locally) · [Report a problem](https://github.com/alpismet/FolderPier/issues/new/choose)
- [MIT license](LICENSE) · Created by [alpismet](https://github.com/alpismet)
