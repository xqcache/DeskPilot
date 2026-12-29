"""Render the release artifact from the checked-out version, before packaging."""
import plistlib
import re
import sys
from pathlib import Path


def version(path):
    with path.open("rb") as source:
        value = plistlib.load(source)["CFBundleShortVersionString"]
    if not re.fullmatch(r"[0-9]+(?:\.[0-9]+){1,2}", value):
        raise ValueError(f"Invalid version in {path}")
    return value


def render(root, tag, repository):
    app = version(root / "Resources/Info.plist")
    mic = version(root / "Drivers/DeskPilotMic/Info.plist")
    if tag != f"v{app}" or not re.fullmatch(r"[\w.-]+/[\w.-]+", repository):
        raise ValueError(f"Expected v{app} and owner/repository")
    path = root / "ReleaseNotes" / f"{app}.md"
    if not path.is_file():
        raise ValueError(f"Missing release notes at {path}")
    notes = path.read_text(encoding="utf-8")
    for token in ("@VERSION@", "@MIC@", "@DOCS@/README.md", "@DOCS@/README.zh-CN.md"):
        if token not in notes:
            raise ValueError(f"Expected {token} in {path}")
    return (notes.replace("@VERSION@", app).replace("@MIC@", mic)
            .replace("@DOCS@", f"https://github.com/{repository}/blob/{tag}"))


if __name__ == "__main__":
    try:
        sys.stdout.write(render(Path(__file__).resolve().parents[1], *sys.argv[1:]))
    except (OSError, ValueError, KeyError) as error:
        sys.exit(str(error))
