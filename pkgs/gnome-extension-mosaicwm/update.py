#!/usr/bin/env python3
"""Bump gnome-extension-mosaicwm to the head of upstream's default branch.

Upstream has no release tags (only a stray "gnome-50"), so the version is
"0-unstable-<commit date>". Uses `nix flake prefetch` for the rev, hash and
date, so it needs neither nix-update nor the GitHub API.
"""

import json
import re
import subprocess
from datetime import datetime, timezone
from pathlib import Path

PKG = Path(__file__).resolve().parent / "package.nix"
REPO = "github:CleoMenezesJr/MosaicWM"


def main() -> None:
    info = json.loads(
        subprocess.run(
            ["nix", "flake", "prefetch", "--json", "--refresh", REPO],
            check=True,
            capture_output=True,
            text=True,
        ).stdout
    )
    rev = info["locked"]["rev"]
    date = datetime.fromtimestamp(info["locked"]["lastModified"], timezone.utc)
    version = f"0-unstable-{date:%Y-%m-%d}"

    text = PKG.read_text()
    old_rev = re.search(r'rev = "([0-9a-f]{40})";', text).group(1)
    if old_rev == rev:
        print(f"gnome-extension-mosaicwm: already at {rev[:7]}")
        return

    for pattern, value in (
        (r'(version = ")[^"]*(";)', version),
        (r'(rev = ")[0-9a-f]{40}(";)', rev),
        (r'(hash = ")[^"]*(";)', info["hash"]),
    ):
        text, n = re.subn(pattern, rf"\g<1>{value}\g<2>", text, count=1)
        assert n == 1, f"pattern not found in {PKG}: {pattern}"
    PKG.write_text(text)

    print(f"gnome-extension-mosaicwm: {old_rev[:7]} -> {rev[:7]} ({version})")
    print(f"  https://github.com/CleoMenezesJr/MosaicWM/compare/{old_rev}...{rev}")


if __name__ == "__main__":
    main()
