"""Exercise both developer scripts' shared Epic lookup without launching MoM."""
import json
import os
from pathlib import Path
import subprocess
import tempfile
import unittest


RESOLVER = Path(__file__).resolve().parents[1] / "scripts/resolve-mom-epic-install.ps1"
GAME = "KINGDOM HEARTS Melody of Memory.exe"


@unittest.skipUnless(os.name == "nt", "Windows launcher integration")
class EpicInstallTests(unittest.TestCase):
    def setUp(self):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.root = Path(directory.name)
        self.game = self.root / "Nested game"
        self.game.mkdir()
        (self.game / GAME).touch()
        self.index = self.root / "installations.jsonl"
        self.legacy = self.root / "Manifests"
        self.row = dict(installationId="mom", dir=str(self.root), platform="Windows", complete=True,
                        namespace="ns", itemId="item", artifactId="app",
                        launchExecutable=f"{self.game.name}/{GAME}")

    def lookup(self, *, registered=True, game=None):
        environment = dict(os.environ, RESOLVER=str(RESOLVER), LEGACY=str(self.legacy),
                           PREVIEW=str(self.index) if registered else "", LOCAL_INDEX=str(self.index),
                           GAME_DIR=str(game or ""))
        script = ("$ErrorActionPreference = 'Stop'; "
                  "& $env:RESOLVER -ManifestRoot $env:LEGACY -PreviewIndex $env:PREVIEW "
                  "-LocalPreviewIndex $env:LOCAL_INDEX -GameDir $env:GAME_DIR | ConvertTo-Json -Compress")
        result = subprocess.run(["powershell.exe", "-NoProfile", "-NonInteractive", "-ExecutionPolicy",
                                 "Bypass", "-Command", script], capture_output=True, text=True,
                                env=environment, check=True, timeout=20)
        return json.loads(result.stdout) if result.stdout.strip() else None

    def test_preview_requires_exact_installation_and_latest_complete_row(self):
        self.index.write_text(json.dumps(self.row) + "\n{", encoding="utf-8-sig")
        self.assertEqual(self.lookup(game=self.game), {
            "GameDir": str(self.game),
            "LaunchUri": "com.epicgames.launcher://apps/ns%3Aitem%3Aapp?action=launch&silent=true",
        })
        self.assertIsNone(self.lookup(game=self.root))
        self.legacy.mkdir()
        self.assertEqual(self.lookup(registered=False), self.lookup())
        (self.legacy / "game.item").write_text(json.dumps(dict(
            InstallLocation=str(self.game), LaunchExecutable=GAME, AppName="legacy app")))
        self.assertIn("/legacy%20app?", self.lookup(registered=False)["LaunchUri"])
        for update in ({"complete": False}, {"artifactId": "bad:id"}, {"platform": "Mac"},
                       {"launchExecutable": str(self.game / GAME)}, {"itemId": None}):
            with self.subTest(update=update):
                self.index.write_text(json.dumps(self.row) + "\n" + json.dumps({**self.row, **update}))
                self.assertIsNone(self.lookup())
