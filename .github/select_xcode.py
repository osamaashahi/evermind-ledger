"""Use the newest numbered release on the hosted runner, excluding previews."""
import os
from pathlib import Path
import re

releases = {}
for app in Path("/Applications").glob("Xcode_*.app"):
    version = re.fullmatch(r"Xcode_(\d+(?:\.\d+)*)\.app", app.name)
    if version:
        releases[tuple(map(int, version[1].split(".")))] = app / "Contents/Developer"
if not releases or max(releases) < (26,):
    raise SystemExit("This runner needs Xcode 26 or later to check Foundation Models.")
selected = releases[max(releases)]
print(f"::notice::Selected {selected}")
with open(os.environ["GITHUB_ENV"], "a") as environment:
    print(f"DEVELOPER_DIR={selected}", file=environment)
