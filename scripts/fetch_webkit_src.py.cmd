1>2# : vim: set ft=python: ^
'''
@echo off & cd %~dp0.. & bin\\uv.exe run python "%~dpf0" %* & exit /b ::'''

# Public-source WebKit fetching is not implemented yet.  Never fall back to
# Kagi's private GCS bucket: that would make a nominally public build depend
# on private credentials and a non-public source archive.

import sys
from pathlib import Path

DOWNLOADS = Path("external/vcpkg/downloads")


def main() -> int:
    ref = Path("ports/webkit-win/WEBKIT_REF").read_text().strip()
    name = f"webkit-src-{ref}.tar.zst"
    archive = DOWNLOADS / name
    if archive.is_file():
        return 0

    print(
        "Public WebKit source acquisition is not configured.\n"
        f"Expected pre-provisioned source archive: {archive}\n"
        f"Pinned WebKit revision: {ref}\n"
        "The previous Kagi GCS archive is private and will not be accessed. "
        "A public WebKit revision, public archive URL, checksum, and "
        "Orion compatibility patches must be added before this build can proceed.",
        file=sys.stderr,
    )
    return 1


if __name__ == "__main__":
    sys.exit(main())
