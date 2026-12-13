1>2# : vim: set ft=python: ^
'''
@echo off & cd %~dp0.. & bin\\uv.exe run python "%~dpf0" %* & exit /b ::'''

# Public-source WebKit fetching is not implemented yet.  Never fall back to
# Kagi's private GCS bucket: that would make a nominally public build depend
# on private credentials and a non-public source archive.

import hashlib
import re
import sys
from pathlib import Path

DOWNLOADS = Path("external/vcpkg/downloads")


def main() -> int:
    ref = Path("ports/webkit-win/WEBKIT_REF").read_text().strip()
    name = f"webkit-src-{ref}.tar.zst"
    archive = DOWNLOADS / name
    checksum_file = Path(f"{archive}.sha256")
    if archive.is_file() and checksum_file.is_file():
        try:
            fields = checksum_file.read_text(encoding="ascii").split()
        except (OSError, UnicodeError) as error:
            print(f"Cannot read SHA-256 sidecar {checksum_file}: {error}", file=sys.stderr)
            return 1
        if not fields:
            print(f"Empty SHA-256 sidecar: {checksum_file}", file=sys.stderr)
            return 1
        expected = fields[0].lower()
        if not re.fullmatch(r"[0-9a-f]{64}", expected):
            print(f"Invalid SHA-256 sidecar: {checksum_file}", file=sys.stderr)
            return 1
        with archive.open("rb") as source:
            actual = hashlib.file_digest(source, "sha256").hexdigest()
        if actual != expected:
            print(f"SHA-256 mismatch for {archive}", file=sys.stderr)
            return 1
        return 0

    print(
        "Public WebKit source acquisition is not configured.\n"
        f"Expected source archive and SHA-256 sidecar: {archive}\n"
        f"Pinned WebKit revision: {ref}\n"
        "The previous Kagi GCS archive is private and will not be accessed. "
        "A public WebKit revision, public archive URL, checksum, and "
        "Orion compatibility patches must be added before this build can proceed.",
        file=sys.stderr,
    )
    return 1


if __name__ == "__main__":
    sys.exit(main())
