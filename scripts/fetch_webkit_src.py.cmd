1>2# : vim: set ft=python: ^
'''
@echo off & cd %~dp0.. & bin\\uv.exe run python "%~dpf0" %* & exit /b ::'''

"""Resolve and fetch the official WebKit main-branch snapshot at the daily cutoff.

The cutoff is 00:00 Beijing time on the previous calendar day. The GitHub
commits API is queried against WebKit's main branch with that UTC cutoff;
only code already present in main at that point is selected. Open/unmerged
PR branches are never fetched. The returned full commit SHA is then fetched
and verified before applying Orion's Windows-only compatibility patches.
"""

import json
import os
import re
import shutil
import subprocess
import sys
import time
import urllib.error
import urllib.parse
import urllib.request
from datetime import datetime, timedelta, timezone
from pathlib import Path

REPOSITORY = "https://github.com/WebKit/WebKit.git"
ORION_PORT_PATCH_REVISION = "4"
API_COMMITS = "https://api.github.com/repos/WebKit/WebKit/commits"
DOWNLOADS = Path("external/vcpkg/downloads")
REF_FILE = Path("ports/webkit-win/WEBKIT_REF")
PORT_MANIFEST = Path("ports/webkit-win/vcpkg.json")
SNAPSHOT_FILE = Path("vendor/webkit-snapshot.json")
BEIJING = timezone(timedelta(hours=8), "Asia/Shanghai")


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


def daily_cutoff() -> datetime:
    now_beijing = datetime.now(BEIJING)
    cutoff_beijing = now_beijing.replace(
        hour=0, minute=0, second=0, microsecond=0
    ) - timedelta(days=1)
    return cutoff_beijing.astimezone(timezone.utc)


def resolve_main_snapshot(cutoff: datetime) -> tuple[str, str]:
    query = urllib.parse.urlencode({
        "sha": "main",
        "until": cutoff.isoformat(timespec="seconds").replace("+00:00", "Z"),
        "per_page": "1",
    })
    url = f"{API_COMMITS}?{query}"
    headers = {
        "Accept": "application/vnd.github+json",
        "User-Agent": "Orion-Windows-WebKit-Snapshot",
        "X-GitHub-Api-Version": "2022-11-28",
    }
    token = os.environ.get("GITHUB_TOKEN") or os.environ.get("GH_TOKEN")
    if token:
        headers["Authorization"] = f"Bearer {token}"

    last_error = None
    for attempt in range(1, 4):
        try:
            request = urllib.request.Request(url, headers=headers)
            with urllib.request.urlopen(request, timeout=45) as response:
                commits = json.loads(response.read().decode("utf-8"))
            if not commits:
                raise RuntimeError(
                    f"GitHub returned no WebKit main commit at/before {cutoff.isoformat()}."
                )
            item = commits[0]
            sha = str(item.get("sha", "")).lower()
            committer_date = item.get("commit", {}).get("committer", {}).get("date", "")
            if not re.fullmatch(r"[0-9a-f]{40}", sha):
                raise RuntimeError(f"GitHub returned an invalid WebKit commit SHA: {sha!r}")
            if not committer_date:
                raise RuntimeError("GitHub commit response has no committer timestamp.")
            actual_date = datetime.fromisoformat(committer_date.replace("Z", "+00:00"))
            if actual_date > cutoff:
                raise RuntimeError(
                    f"GitHub selected a commit newer than the cutoff: {committer_date} > {cutoff.isoformat()}."
                )
            return sha, committer_date
        except Exception as error:
            last_error = error
            if attempt < 3:
                print(f"WebKit snapshot lookup attempt {attempt} failed: {error}")
                time.sleep(5 * attempt)
    raise RuntimeError(f"Unable to resolve official WebKit main snapshot: {last_error}")


def apply_navigation_action_input_api_patch(source: Path) -> None:
    """Expose the native input data already carried by WebKit navigation actions."""
    header = source / "Source/WebKit/UIProcess/API/C/WKNavigationActionRef.h"
    implementation = source / "Source/WebKit/UIProcess/API/C/WKNavigationActionRef.cpp"
    if not header.is_file() or not implementation.is_file():
        raise FileNotFoundError("WebKit WKNavigationAction C API source files are missing.")

    header_text = header.read_text(encoding="utf-8")
    header_anchor = "WK_EXPORT bool WKNavigationActionHasUnconsumedUserGesture(WKNavigationActionRef action);"
    header_patch = """WK_EXPORT bool WKNavigationActionHasUnconsumedUserGesture(WKNavigationActionRef action);

// Windows-stable modifier bitmask matching Windows.System.VirtualKeyModifiers.
enum {
    kWKNavigationActionModifierControl = 1u << 0,
    kWKNavigationActionModifierAlt = 1u << 1,
    kWKNavigationActionModifierShift = 1u << 2,
    kWKNavigationActionModifierWindows = 1u << 3,
};
// 0 = none, 1 = left, 2 = middle, 3 = right, 4 = back, 5 = forward.
WK_EXPORT uint32_t WKNavigationActionGetModifierFlags(WKNavigationActionRef action);
WK_EXPORT uint32_t WKNavigationActionGetButtonNumber(WKNavigationActionRef action);"""
    if header_patch not in header_text:
        if header_text.count(header_anchor) != 1:
            raise RuntimeError("WKNavigationActionRef.h no longer matches the expected API insertion point.")
        header_text = header_text.replace(header_anchor, header_patch, 1)
        if "#include <stdint.h>" not in header_text:
            header_text = header_text.replace("#include <WebKit/WKBase.h>", "#include <WebKit/WKBase.h>\n#include <stdint.h>", 1)
        header.write_text(header_text, encoding="utf-8", newline="\n")
        print("Added public C getters for navigation modifier flags and mouse button.")
    else:
        print("Verified public navigation input getters.")

    implementation_text = implementation.read_text(encoding="utf-8")
    include_anchor = '#include "WKAPICast.h"'
    include_patch = '#include "WKAPICast.h"\n#include "WebEventModifier.h"\n#include "WebMouseEvent.h"'
    if include_patch not in implementation_text:
        if implementation_text.count(include_anchor) != 1:
            raise RuntimeError("WKNavigationActionRef.cpp no longer matches the expected include insertion point.")
        implementation_text = implementation_text.replace(include_anchor, include_patch, 1)

    function_anchor = """WK_EXPORT bool WKNavigationActionHasUnconsumedUserGesture(WKNavigationActionRef action)
{
    return WebKit::toImpl(action)->isProcessingUnconsumedUserGesture();
}"""
    function_patch = function_anchor + """

WK_EXPORT uint32_t WKNavigationActionGetModifierFlags(WKNavigationActionRef action)
{
    auto modifiers = WebKit::toImpl(action)->modifiers();
    uint32_t flags = 0;
    if (modifiers.contains(WebKit::WebEventModifier::ControlKey))
        flags |= kWKNavigationActionModifierControl;
    if (modifiers.contains(WebKit::WebEventModifier::AltKey))
        flags |= kWKNavigationActionModifierAlt;
    if (modifiers.contains(WebKit::WebEventModifier::ShiftKey))
        flags |= kWKNavigationActionModifierShift;
    if (modifiers.contains(WebKit::WebEventModifier::MetaKey))
        flags |= kWKNavigationActionModifierWindows;
    return flags;
}

WK_EXPORT uint32_t WKNavigationActionGetButtonNumber(WKNavigationActionRef action)
{
    switch (WebKit::toImpl(action)->mouseButton()) {
    case WebKit::WebMouseEventButton::Left: return 1;
    case WebKit::WebMouseEventButton::Middle: return 2;
    case WebKit::WebMouseEventButton::Right: return 3;
    case WebKit::WebMouseEventButton::Back: return 4;
    case WebKit::WebMouseEventButton::Forward: return 5;
    case WebKit::WebMouseEventButton::None: return 0;
    }
    return 0;
}"""
    if function_patch not in implementation_text:
        if implementation_text.count(function_anchor) != 1:
            raise RuntimeError("WKNavigationActionRef.cpp no longer matches the expected function insertion point.")
        implementation_text = implementation_text.replace(function_anchor, function_patch, 1)
    implementation.write_text(implementation_text, encoding="utf-8", newline="\n")
    # PlatformWin.cmake owns the Windows WebKit DLL source list. The common
    # API directory is not an automatic source glob, so compile this C API
    # translation unit explicitly into WebKit2.dll.
    platform_win = source / "Source/WebKit/PlatformWin.cmake"
    if not platform_win.is_file():
        raise FileNotFoundError("WebKit Windows platform source list is missing.")
    platform_text = platform_win.read_text(encoding="utf-8")
    source_entry = "    UIProcess/API/C/WKNavigationActionRef.cpp"
    if source_entry not in platform_text:
        platform_anchor = "    UIProcess/API/C/WKViewportAttributes.cpp"
        if platform_text.count(platform_anchor) != 1:
            raise RuntimeError(
                "PlatformWin.cmake no longer matches the expected WebKit API source insertion point."
            )
        platform_text = platform_text.replace(
            platform_anchor, platform_anchor + "\n" + source_entry, 1
        )
        platform_win.write_text(platform_text, encoding="utf-8", newline="\n")
        print("Added WKNavigationActionRef.cpp to the Windows WebKit2 source list.")
    else:
        print("Verified WKNavigationActionRef.cpp is compiled into WebKit2.dll.")

    print("Verified native navigation modifier/button getter implementations.")


def apply_windows_source_compatibility_patch(source: Path) -> None:
    """Apply narrowly scoped Windows fixes to the verified public WebKit source."""
    target = source / "Source/WebKit/UIProcess/API/APIContentRuleListStore.cpp"
    original = "writeToFile(WebKit::NetworkCache::Data(sourceJSON.span8()));"
    patched = "writeToFile(WebKit::NetworkCache::Data(asByteSpan(sourceJSON.span8())));"

    if not target.is_file():
        raise FileNotFoundError(f"Expected WebKit source file is missing: {target}")

    source_text = target.read_text(encoding="utf-8")
    changed = False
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
        source_text = source_text.replace(
            default_store_anchor, default_store_impl + default_store_anchor, 1
        )
        changed = True
        print("Added the Windows ContentRuleListStore::defaultStorePath implementation")
    else:
        print("Verified Windows ContentRuleListStore::defaultStorePath patch")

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
        print("Verified WebKit NetworkCache byte-span patch")

    if changed:
        target.write_text(source_text, encoding="utf-8", newline="\n")


    apply_navigation_action_input_api_patch(source)

def write_snapshot_metadata(ref: str, cutoff_utc: datetime, committer_date: str, source_kind: str) -> None:
    SNAPSHOT_FILE.parent.mkdir(parents=True, exist_ok=True)
    metadata = {
        "repository": "https://github.com/WebKit/WebKit",
        "branch": "main",
        "policy": "previous-day-00:00-Asia/Shanghai",
        "cutoff_beijing": cutoff_utc.astimezone(BEIJING).isoformat(),
        "cutoff_utc": cutoff_utc.isoformat(),
        "commit": ref,
        "commit_committer_date": committer_date or None,
        "selection": source_kind,
        "note": (
            "This is an upstream main-branch source snapshot, not a WebKit "
            "Windows stable release. Only code reachable from main is selected."
        ),
    }
    SNAPSHOT_FILE.write_text(
        json.dumps(metadata, indent=2, ensure_ascii=False) + "\n",
        encoding="utf-8",
        newline="\n",
    )


def main() -> int:
    cutoff = daily_cutoff()
    override = os.environ.get("ORION_WEBKIT_REF", "").strip().lower()
    if override:
        if not re.fullmatch(r"[0-9a-f]{40}", override):
            print(f"Invalid ORION_WEBKIT_REF override: {override!r}", file=sys.stderr)
            return 1
        ref = override
        committer_date = os.environ.get("ORION_WEBKIT_COMMITTER_DATE", "")
        source_kind = "shared-from-build-webkit-job"
        cutoff_text = os.environ.get("ORION_WEBKIT_CUTOFF_UTC", "")
        if cutoff_text:
            cutoff = datetime.fromisoformat(cutoff_text.replace("Z", "+00:00"))
        print(f"Using the exact WebKit snapshot selected by build-webkit: {ref}")
    else:
        try:
            ref, committer_date = resolve_main_snapshot(cutoff)
        except Exception as error:
            print(str(error), file=sys.stderr)
            return 1
        source_kind = "GitHub WebKit main commits API"
        print(
            "Resolved WebKit main snapshot: "
            f"{ref} (committer date {committer_date}; "
            f"cutoff {cutoff.astimezone(BEIJING).isoformat()} Beijing)"
        )

    try:
        DOWNLOADS.mkdir(parents=True, exist_ok=True)
        REF_FILE.write_text(ref + "\n", encoding="ascii", newline="\n")
        port_manifest = json.loads(PORT_MANIFEST.read_text(encoding="utf-8"))
        port_version = f"{ref}-orion-win-input-api-{ORION_PORT_PATCH_REVISION}"
        if port_manifest.get("version-string") != port_version:
            port_manifest["version-string"] = port_version
            PORT_MANIFEST.write_text(
                json.dumps(port_manifest, indent=2) + "\n",
                encoding="utf-8",
                newline="\n",
            )
            print(
                "Updated WebKit vcpkg ABI identity: "
                f"{port_version} (upstream source {ref})"
            )
        else:
            print(f"WebKit vcpkg ABI identity already matches: {port_version}")
    except (OSError, json.JSONDecodeError) as error:
        print(f"Unable to update WebKit source identity: {error}", file=sys.stderr)
        return 1

    source = DOWNLOADS / f"webkit-src-{ref}"
    verified_stamp = DOWNLOADS / f"webkit-src-{ref}.orion-verified"
    if source.exists():
        try:
            actual = run_git("rev-parse", "HEAD", cwd=source)
            if actual == ref:
                apply_windows_source_compatibility_patch(source)
                verified_stamp.write_text(ref + "\n", encoding="ascii", newline="\n")
                write_snapshot_metadata(ref, cutoff, committer_date, source_kind)
                print(f"Verified public WebKit checkout {ref}")
                return write_github_output(ref, cutoff, committer_date)
        except (subprocess.CalledProcessError, OSError, RuntimeError):
            pass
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

    try:
        apply_windows_source_compatibility_patch(source)
    except (OSError, RuntimeError) as error:
        print(f"WebKit Windows compatibility patch failed: {error}", file=sys.stderr)
        return 1

    verified_stamp.write_text(actual + "\n", encoding="ascii", newline="\n")
    write_snapshot_metadata(ref, cutoff, committer_date, source_kind)
    print(f"Fetched and verified official WebKit main snapshot {actual}")
    return write_github_output(ref, cutoff, committer_date)


def write_github_output(ref: str, cutoff: datetime, committer_date: str) -> int:
    output_path = os.environ.get("GITHUB_OUTPUT")
    if output_path:
        with open(output_path, "a", encoding="utf-8", newline="\n") as output:
            output.write(f"ref={ref}\n")
            output.write(f"cutoff_utc={cutoff.isoformat()}\n")
            output.write(f"committer_date={committer_date}\n")
    return 0


if __name__ == "__main__":
    sys.exit(main())
