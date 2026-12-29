"""Release preflight regression tests. No Git operations or external calls."""
import plistlib
import runpy
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
render = runpy.run_path(str(ROOT / "Tools/release-notes.py"))["render"]


class ReleaseNotesTests(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name)
        for relative, value in (("Resources/Info.plist", "9.8.7"),
                                ("Drivers/DeskPilotMic/Info.plist", "3.2.1")):
            path = self.root / relative
            path.parent.mkdir(parents=True)
            path.write_bytes(plistlib.dumps({"CFBundleShortVersionString": value}))
        self.notes = self.root / "ReleaseNotes/9.8.7.md"
        self.notes.parent.mkdir()
        self.notes.write_text("DeskPilot @VERSION@ with Mic @MIC@\n"
                              "@DOCS@/README.md\n@DOCS@/README.zh-CN.md\n")

    def test_new_versions_come_from_the_two_plists(self):
        text = render(self.root, "v9.8.7", "example/ExampleApp")
        self.assertIn("DeskPilot 9.8.7 with Mic 3.2.1", text)
        for readme in ("README.md", "README.zh-CN.md"):
            self.assertIn(f"https://github.com/example/ExampleApp/blob/v9.8.7/{readme}", text)
        self.assertNotIn("@", text)

    def test_mismatch_missing_or_stale_notes_block_publication(self):
        with self.assertRaises(ValueError):
            render(self.root, "v9.8.6", "example/ExampleApp")
        self.notes.write_text("DeskPilot 9.8.6")
        with self.assertRaises(ValueError):
            render(self.root, "v9.8.7", "example/ExampleApp")
        self.notes.unlink()
        with self.assertRaises(ValueError):
            render(self.root, "v9.8.7", "example/ExampleApp")


if __name__ == "__main__":
    unittest.main()
