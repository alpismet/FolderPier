# FolderPier for scripts and AI agents

[Home](../README.md) · [User guide](GUIDE.md) · [Agent skill](../integrations/folderpier/SKILL.md)

The CLI runs on the Mac, even with the main window closed. It shares the app's library, transfer journal and validation rules. It requires the caller's normal filesystem permissions. No daemon, API key or listening port is involved.

## Start here

After the [local build](../README.md#get-started), from the repository root, add the helper to your current shell.

```sh
export PATH="$PWD/.build/FolderPier.app/Contents/Helpers:$PATH"
folderpier help
folderpier list
folderpier review
```

For an installed app, use `~/Applications/FolderPier.app/Contents/Helpers/folderpier` or the corresponding path in `/Applications`. A headless source build is available with `swift build -c release --product PierCLI`. Its executable is `.build/release/PierCLI`.

An agent that can run local processes can call the CLI directly. For skills-compatible tools, copy the [folderpier directory](../integrations/folderpier) into the tool's user skills directory. A chat service with no access to the Mac needs a local execution environment. Finder approval and file-access prompts remain under macOS control.

Try asking your agent to “List disconnected folders, find any saved filenames containing interview and include their capture dates. Leave the library unchanged.”

## Protocol 1

```text
folderpier [--library /absolute/directory] [--apply [--expect PLAN_ID]] COMMAND [ARGUMENTS...]
```

- One JSON value goes to stdout. Success returns `protocolVersion`, `ok`, `command`, `preview` and `result`. Failure returns `protocolVersion`, `ok: false` and `error`. Exit codes are 0 for success, 2 for invalid usage and 1 for an operation failure.
- Use absolute paths and separate arguments. Dates use ISO 8601. Pass UUIDs from the latest applied result or `list`. Preview UUIDs and staging paths are provisional.
- Every change needs `--apply` before the command. Without it, a change is a preview. `move` and `return` also require `--expect` and the preview's `result.planID`. The plan binds folder identities, the prior entry and the tree manifest. It grants no permissions.
- `--library` selects an isolated catalog. It does **not** confine the filesystem paths a command can touch. Use disposable paths for experiments.

## Read operations

| Invocation | Result |
| --- | --- |
| `help` | Operation names, ordered arguments and change flags |
| `drives` | Visible local volumes with usable identifiers |
| `finder-status` | Read the OS switch (`enabled`) and the local module profile (`embeddedProfile`). `profileRequired` indicates an unprovisioned build. `extensionRequired` indicates the toggle is unavailable or off. Neither flag proves a successful mount. |
| `list` | `entries[].link`, `entries[].mounted`, optional `problem`, `images[].folder`, `images[].sourceAvailable`, `collections`, `collectionProblems` by ID and optional `transfer` |
| `status LINK_ID` | A freshly checked entry. A missing `problem` means available |
| `review` | Pending transfer with named paths, plan ID and possible actions, or `null` |
| `search LINK_ID\|all QUERY` | Saved matches with capture dates. Pass an empty query for all names |

## Operations with previews

| Invocation | Effect of applying |
| --- | --- |
| `link SOURCE PARENT NAME` | Reserve an empty, read-only project directory. Connect separately with `mount` |
| `image-add IMAGE PARENT NAME` | Inspect an unmounted, dedicated APFS `.sparseimage` read-only and create the initial offline catalog at an unused path |
| `image IMAGE_ID ACTION` | Run `connect`, `disconnect`, `showDrive`, `hideDrive` or `forget` |
| `mount LINK_ID` / `unmount LINK_ID` | Connect or disconnect a managed project directory. Mounting requires the enabled FSKit extension on macOS 26+ |
| `forget LINK_ID` | Remove the verified empty directory or trash a matching legacy shortcut along with clearing its record and catalog. The original stays on disk |
| `forget-record LINK_ID` | Legacy shortcuts only. Drop the record and catalog, keeping the shortcut |
| `open LINK_ID` | Open the checked original in Finder |
| `reveal LINK_ID` | Select the project link in Finder |
| `copy LINK_ID project\|original` | Replace the clipboard with the selected path. Preview returns just the path in `result` |
| `move SOURCE DESTINATION_PARENT` | Copy, verify, exchange and leave a review |
| `return LINK_ID` | Copy back and leave a review |
| `resolve TRANSFER_ID ACTION` | Attempt `resume`, `undo`, `keep`, `recycle`, `discard` or `abandon` according to the [journal phase](GUIDE.md#recover-a-transfer) |
| `capture LINK_ID` | Save or refresh a filename catalog |
| `clear LINK_ID` | Remove the saved filename catalog |
| `collection PAIR_ID ACTION` | Check legacy shortcuts with `sync`, `pause`, `enable` or `forget` |
| `finder` | Publish the status folder and return its path |

### Managed folders in 1.2

Check for `mount` and `forget-record` in `help` before using this preview. Older versions create symlinks. A missing `problem` means the source passed its checks. Confirm `mounted: true` separately before using a managed project path. Complete transfer review before mounting. Only a connected FSKit folder exposes the source in place.

`review` reports `paths.incomplete` when a journal identifies a copy before exchange. Preview `resolve ID discard`, check the exact path and get approval to move it to Trash. Applying repeats the checks. `abandon` retains the files. A previously closed journal cannot prove ownership of leftover files.

### Image folders

Read `result.images[].folder.id` from `list`. This UUID differs from the backing file’s numeric `imageID`. An absent `problem` means the mount is verified. For `offline`, check `sourceAvailable` and `folder.imageDirectory.volumeName`. Ask for the original drive when the source is missing. Previewing registration checks the paths and attachment state. Applying also probes the contents. A preview never attaches a disk.

```sh
folderpier image-add "$HOME/Work.sparseimage" "$HOME/Studio" "Footage"
folderpier --apply image-add "$HOME/Work.sparseimage" "$HOME/Studio" "Footage"
folderpier list
# Set ID to the applied folder UUID after checking the project and source paths.
folderpier image "$ID" connect
folderpier --apply image "$ID" connect
folderpier list
```

Use the same preview and apply sequence for the remaining actions. Disconnect through FolderPier to refresh the [Finder catalog](GUIDE.md#expandable-folders-in-finder) before ejecting the source drive. Forgetting an offline folder leaves the image and references in place. The `search` command operates on captured link indexes only.

`review` lists phase candidates. A preview of `resolve` checks eligibility and can still fail when applied. `recycle` sends the retained original to the Trash and requires an explicit user decision. Read and save `result.paths` before ending review. A failed operation may have created a journal. Inspect `review` before any retry.

## Python example

This example previews a move and prints the verified destination. It leaves the files in place. Call `apply_move` separately only after reviewing the plan and obtaining authorization. Use one function call per process and pass arguments directly.

```python
import json
import subprocess

def pier(*args):
    process = subprocess.run(["folderpier", *args], capture_output=True, text=True)
    data = json.loads(process.stdout)
    if data["protocolVersion"] != 1 or process.returncode or not data["ok"]:
        raise RuntimeError(data.get("error", "Unexpected FolderPier response"))
    return data["result"]

def apply_move(args, plan):
    return pier("--apply", "--expect", plan["planID"], *args)

args = ("move", "/Projects/Studio/Footage", "/Volumes/Studio SSD")
if pier("review") is None:
    plan = pier(*args)
    print(plan["paths"]["output"], plan["transfer"]["bytes"])
```

If the result is `changed`, inspect a fresh preview. For `offline`, `differentVolume`, `moved` or `conflict`, preserve existing data and check identities. For `busy`, another writer holds the lock. For `recovery`, inspect the journal. Avoid printing full library responses to shared logs, since they contain personal paths.

## Verify the integration

```sh
python3 Scripts/test-cli.py
```

The tests use disposable folders and an isolated library. They cover discovery, link lifecycle, offline search, stale approvals, transfer review, return and rejection of obsolete shortcut creation. Clipboard and Finder actions are previewed to avoid changing the desktop.
