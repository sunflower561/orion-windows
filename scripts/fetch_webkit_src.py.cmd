1>2# : vim: set ft=python: ^
'''
@echo off & cd %~dp0.. & bin\\uv.exe run python "%~dpf0" %* & exit /b ::'''

"""Fetch the exact public WebKit Git commit used by the Windows port.

Git verifies every fetched object against the pinned commit hash. No Kagi
repository, private archive, GCS bucket, or credentials are consulted.
"""

import json
import shutil
import subprocess
import sys
from pathlib import Path

REPOSITORY = "https://github.com/WebKit/WebKit.git"
DOWNLOADS = Path("external/vcpkg/downloads")
REF_FILE = Path("ports/webkit-win/WEBKIT_REF")
PORT_MANIFEST = Path("ports/webkit-win/vcpkg.json")


def run_git(*args: str, cwd: Path | None = None) -> str:
    command = ["git", "-c", "core.autocrlf=false", "-c", "core.longpaths=true"]
    if cwd is not None:
        command += ["-C", str(cwd)]
    command += list(args)
    result = subprocess.run(
        command, check=False, text=True, stdout=subprocess.PIPE,
        stderr=subprocess.STDOUT,
    )
    if result.stdout:
        print(result.stdout, end="")
    if result.returncode:
        raise subprocess.CalledProcessError(
            result.returncode, command, output=result.stdout
        )
    return result.stdout.strip()


def apply_windows_source_compatibility_patch(source: Path) -> None:
    """Apply narrowly scoped Windows fixes to the verified public WebKit source."""
    target = source / "Source/WebKit/UIProcess/API/APIContentRuleListStore.cpp"
    original = "writeToFile(WebKit::NetworkCache::Data(sourceJSON.span8()));"
    patched = "writeToFile(WebKit::NetworkCache::Data(asByteSpan(sourceJSON.span8())));"

    if not target.is_file():
        raise FileNotFoundError(f"Expected WebKit source file is missing: {target}")

    source_text = target.read_text(encoding="utf-8")
    changed = False

    # The generic ContentRuleListStore constructor references defaultStorePath(),
    # but upstream only supplies that implementation for Cocoa and GLib ports.
    # Windows has neither backend. Match the GTK/WPE dummy implementation so
    # the Windows WebKit2.dll link has a definition; Orion uses explicit paths.
    default_store_anchor = """ContentRuleListStore::ContentRuleListStore()
    : ContentRuleListStore(defaultStorePath())
{
}"""
    default_store_impl = """#if OS(WINDOWS)
WTF::String ContentRuleListStore::defaultStorePath()
{
    ASSERT_NOT_REACHED();
    return { };
}
#endif

"""
    if default_store_impl.strip() not in source_text:
        if source_text.count(default_store_anchor) != 1:
            raise RuntimeError(
                "APIContentRuleListStore.cpp no longer matches the expected "
                "Windows defaultStorePath insertion point; refusing to patch."
            )
        source_text = source_text.replace(default_store_anchor, default_store_impl + default_store_anchor, 1)
        changed = True
        print("Added the missing Windows ContentRuleListStore::defaultStorePath implementation")
    else:
        print("Verified Windows ContentRuleListStore::defaultStorePath implementation is already applied")

    if patched not in source_text:
        if source_text.count(original) != 1:
            raise RuntimeError(
                "WebKit source no longer matches the expected NetworkCache::Data call; "
                "refusing to apply an unverified compatibility patch."
            )
        source_text = source_text.replace(original, patched, 1)
        changed = True
        print("Applied explicit byte-span conversion for WebKit NetworkCache::Data")
    else:
        print("Verified WebKit Latin-1 NetworkCache compatibility patch is already applied")

    if changed:
        target.write_text(source_text, encoding="utf-8", newline="\n")


def main() -> int:
    ref = REF_FILE.read_text(encoding="ascii").strip()
    if len(ref) != 40 or any(ch not in "0123456789abcdef" for ch in ref):
        print(f"Invalid pinned WebKit Git commit: {ref!r}", file=sys.stderr)
        return 1

    # vcpkg includes the overlay port manifest version in the package ABI.
    # Keep it equal to WEBKIT_REF so a WebKit source revision can never reuse
    # a binary built from a different upstream commit.
    try:
        port_manifest = json.loads(PORT_MANIFEST.read_text(encoding="utf-8"))
    except (OSError, json.JSONDecodeError) as error:
        print(f"Unable to read WebKit port manifest: {error}", file=sys.stderr)
        return 1
    # vcpkg includes the overlay port version in its package ABI. Keep
    # this generated version synchronized with the upstream Git object ID
    # automatically; developers only update WEBKIT_REF, never a second pin.
    if port_manifest.get("version-string") != ref:
        port_manifest["version-string"] = ref
        PORT_MANIFEST.write_text(
            json.dumps(port_manifest, indent=2) + "\\n",
            encoding="utf-8",
            newline="\\n",
        )
        print(f"Updated WebKit vcpkg ABI version from upstream commit: {ref}")
    else:
        print(f"WebKit vcpkg ABI version already matches upstream commit: {ref}")

    DOWNLOADS.mkdir(parents=True, exist_ok=True)
    source = DOWNLOADS / f"webkit-src-{ref}"
    verified_stamp = DOWNLOADS / f"webkit-src-{ref}.orion-verified"
    if source.exists():
        try:
            actual = run_git("rev-parse", "HEAD", cwd=source)
            if actual == ref:
                apply_windows_source_compatibility_patch(source)
                verified_stamp.write_text(ref + "\n", encoding="ascii")
                print(f"Verified public WebKit checkout {ref}")
                return 0
        except (subprocess.CalledProcessError, OSError):
            pass
        # Only remove the exact generated checkout beneath vcpkg downloads.
        if source.resolve().parent != DOWNLOADS.resolve():
            print(f"Refusing to remove unexpected path: {source}", file=sys.stderr)
            return 1
        shutil.rmtree(source)
        verified_stamp.unlink(missing_ok=True)
    else:
        verified_stamp.unlink(missing_ok=True)

    source.mkdir(parents=True)
    try:
        run_git("init", cwd=source)
        run_git("remote", "add", "origin", REPOSITORY, cwd=source)
        run_git("fetch", "--depth=1", "--no-tags", "origin", ref, cwd=source)
        run_git("checkout", "--detach", "FETCH_HEAD", cwd=source)
        actual = run_git("rev-parse", "HEAD", cwd=source)
    except (subprocess.CalledProcessError, OSError) as error:
        print(f"Public WebKit fetch failed: {error}", file=sys.stderr)
        return 1

    if actual != ref:
        print(
            f"WebKit commit verification failed: expected {ref}, got {actual}",
            file=sys.stderr,
        )
        return 1

    # Apply a narrowly scoped Windows compatibility fix after verifying the
    # upstream commit. The patch is idempotent and fails closed if upstream
    # changes the expected source statement.
    try:
        apply_windows_source_compatibility_patch(source)
    except (OSError, RuntimeError) as error:
        print(f"WebKit Windows compatibility patch failed: {error}", file=sys.stderr)
        return 1

    # Pass the independently verified object ID to CMake. vcpkg can run Git
    # with a different environment/PATH, so it must not re-resolve HEAD.
    verified_stamp.write_text(actual + "\n", encoding="ascii")
    print(f"Fetched and verified public WebKit commit {actual}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
