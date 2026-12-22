"""Exercise the packaged JSON contract against isolated paths. No Finder windows."""
import json
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest


EXECUTABLE = Path(__file__).resolve().parents[1] / ".build/FolderPier.app/Contents/Helpers/folderpier"
if len(sys.argv) > 1:
    EXECUTABLE = Path(sys.argv.pop(1)).resolve()


class CommandTests(unittest.TestCase):
    def setUp(self):
        workspace = tempfile.TemporaryDirectory(prefix="FolderPier-CLI-")
        self.addCleanup(workspace.cleanup)
        self.root = Path(workspace.name).resolve()
        self.store = self.root / "library"
        self.project = self.root / "Film Studio"
        self.drive = self.root / "Media"
        self.project.mkdir()
        self.drive.mkdir()

    def call(self, *args, error=None):
        proc = subprocess.run([EXECUTABLE, "--library", self.store, *args],
                              capture_output=True, text=True, timeout=30)
        value = json.loads(proc.stdout)
        self.assertEqual(value["protocolVersion"], 1)
        if error:
            self.assertEqual(value["error"], error)
            self.assertFalse(value["ok"])
            self.assertNotEqual(proc.returncode, 0)
            return
        self.assertEqual(proc.returncode, 0, value)
        self.assertTrue(value["ok"])
        self.assertEqual(value["preview"], args[0] != "--apply" and
                         args[0] not in {"list", "help", "drives", "review", "status", "search"})
        return value["result"]

    def test_discovery_and_preview(self):
        schema = self.call("help")
        self.assertIn("move", schema["operations"])
        self.assertIn("image-add", schema["operations"])
        self.assertIn("image", schema["operations"])
        self.assertTrue(self.call("drives"))
        self.assertEqual(self.call("list")["entries"], [])
        self.assertIsNone(self.call("review"))
        self.call("link", self.drive, self.project, "2")
        self.call("link", "relative", self.project, "2", error="invalidRequest")
        self.call("--apply", "list", error="invalidRequest")
        self.assertFalse((self.project / "2").is_symlink())
        self.assertFalse(self.store.exists())

    def test_image_preview_never_mounts_or_writes(self):
        image = self.drive / "Studio.sparseimage"
        image.write_bytes(b"preview only")
        self.assertEqual(self.call("list")["images"], [])
        row = self.call("image-add", image, self.project, "3")
        self.assertEqual(row["file"], image.name)
        self.call("image", row["id"], "unknown", error="invalidRequest")
        self.call("image", row["id"], "connect", error="notFound")
        self.assertFalse((self.project / "3").exists())
        self.assertFalse(self.store.exists())
        self.assertEqual(image.read_bytes(), b"preview only")

    def test_existing_link_and_catalog(self):
        link = self.project / "2"
        uid = self.call("--apply", "link", self.drive, self.project, "2")["id"]
        self.assertTrue(link.is_symlink())
        self.assertNotIn("problem", self.call("status", uid))
        self.call("open", uid)
        self.call("reveal", uid)
        copied = Path(self.call("copy", uid, "project"))
        self.assertEqual(copied.parent.resolve() / copied.name, link)
        self.assertEqual(Path(self.call("copy", uid, "original")).resolve(), self.drive)
        (link / "café.txt").write_text("clip")
        self.assertEqual((self.drive / "café.txt").read_text(), "clip")
        self.call("--apply", "capture", uid)
        path = Path(self.call("--apply", "finder")) / "folderpier-status.json"
        self.assertEqual(json.loads(path.read_text())[0]["state"], "available")
        link.unlink()
        self.assertEqual(self.call("status", uid)["problem"], "missingLink")
        self.call("--apply", "repair", uid)
        self.drive.rename(self.root / "Moved")
        matches = self.call("search", "all", "café")[0]["matches"]
        self.assertEqual(len(matches), 1)
        self.assertEqual(matches[0]["path"], "café.txt")
        self.call("--apply", "clear", uid)
        self.assertFalse(self.call("search", uid, "café"))
        self.call("--apply", "forget", uid)
        self.assertTrue(link.is_symlink())
        self.assertEqual(json.loads(path.read_text()), [])

    def test_transfer_confirmation_and_return(self):
        local = self.project / "3"
        local.mkdir()
        item = local / "Take.mov"
        item.write_bytes(b"take A")
        args = ("move", local, self.drive)
        stale = self.call(*args)["planID"]
        self.call("--apply", *args, error="invalidRequest")
        item.write_bytes(b"take B")
        self.call("--apply", "--expect", stale, *args, error="changed")
        self.assertIsNone(self.call("review"))
        plan = self.call(*args)["planID"]
        job = self.call("--apply", "--expect", plan, *args)
        self.assertTrue(local.is_symlink())
        self.assertEqual(job, self.call("review"))
        uid = job["transfer"]["id"]
        self.call("resolve", uid, "undo")
        self.call("--apply", "resolve", uid, "keep")
        back = self.call("return", uid)
        result = self.call("--apply", "--expect", back["planID"], "return", uid)
        self.assertNotIn("recycle", result["actions"])
        self.call("--apply", "resolve", result["transfer"]["id"], "keep")
        self.assertFalse(local.is_symlink())
        self.assertEqual(item.read_bytes(), b"take B")
        self.assertFalse(self.call("list")["entries"])

    def test_collection_actions_preserve_unmanaged_items(self):
        (self.project / "taken").write_bytes(b"local")
        (self.drive / "taken").write_bytes(b"drive")
        pair = self.call("collect", self.drive, self.project)
        self.assertEqual(pair["conflicts"], ["taken"])
        pair_id = self.call("--apply", "collect", self.drive, self.project)["id"]
        self.assertEqual(self.call("list")["collectionProblems"][pair_id], "conflict")
        args = ("--apply", "collection", pair_id)
        self.assertFalse(self.call(*args, "pause")["enabled"])
        (self.drive / "added").mkdir()
        self.assertTrue(self.call(*args, "enable")["enabled"])
        self.assertTrue((self.project / "added").is_symlink())
        self.call(*args, "sync")
        self.call(*args, "forget")
        self.assertTrue((self.project / "added").is_symlink())
        self.assertEqual((self.project / "taken").read_bytes(), b"local")
        self.assertFalse(self.call("list")["collections"])


if __name__ == "__main__":
    unittest.main()
