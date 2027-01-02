"""Guard the reviewed screen inventory and the checked-in standalone document."""
from pathlib import Path
import subprocess
import sys
import unittest


class CanvasTests(unittest.TestCase):
    def test_reviewed_app_sources_and_offline_document(self):
        root = Path(__file__).resolve().parents[1]
        subprocess.run([sys.executable, "-B", "Docs/Canvas/src/build.py", "--check"],
                       cwd=root, check=True)
