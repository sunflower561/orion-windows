# WebKit Windows snapshot policy

Orion Windows does not treat WebKitGTK releases as Windows releases. The upstream
WebKit project has a Windows port, but it does not publish a regular, independent
Windows stable-release channel. Orion therefore uses a reproducible upstream
source snapshot rather than mislabeling GTK binaries or tags as Windows Stable.

## Daily source selection

- The daily cutoff is **00:00 Asia/Shanghai (UTC+8) on the previous calendar day**.
- The scheduled workflow starts at 00:10 Beijing time (16:10 UTC).
- The GitHub commits API is queried against the official `WebKit/WebKit` `main`
  branch with that cutoff. This selects the latest main-branch commit at or before
  the cutoff; unmerged PR head branches are not considered.
- The full 40-character commit SHA is written to `ports/webkit-win/WEBKIT_REF`
  in the runner workspace, checked out exactly, and verified with Git.
- The same SHA, cutoff, and commit timestamp are passed from the WebKit job to
  the Orion job. The two jobs cannot silently build different WebKit revisions.
- A lookup, fetch, checksum, or source-compatibility failure stops the build.
  There is no fallback to an older WebKit revision or to WebKitGTK.

This is a **daily delayed upstream-main snapshot**, not a formal Windows stable
release. GitHub's commit history timestamps are used to select the main-branch
snapshot; the chosen SHA is the definitive reproducibility identifier.

## Build and dependency safeguards

- Orion's Windows-specific WebKit patches are applied only after the upstream
  commit is fetched and verified. Patches are idempotent and fail closed when
  their expected source context changes.
- The WebKit overlay port version is synchronized to the exact upstream SHA,
  so vcpkg computes a distinct ABI for each WebKit source revision.
- vcpkg's native compiler tracking remains enabled. The selected MSVC toolset,
  vcpkg tool manifest, and exact LLVM/Clang release are additional ABI inputs.
  Both Windows jobs install and verify the same official stable LLVM release.
- WebKit and its dependencies are built in a separate job. The Orion job restores
  only ABI-matched binary packages and uses `--only-binarycaching`; it cannot
  silently rebuild a different dependency set.
- CEF is resolved from Spotify's official Windows x64 index using the Stable
  channel only. The exact installed version is checked, the official archive
  SHA-1 is verified, downloads are retried up to three times, and any channel,
  download, checksum, or setup mismatch fails closed.
- LLVM is resolved from the official GitHub latest-stable release endpoint. The
  Windows x64 MSI is verified against GitHub's published SHA-256 digest before
  installation; missing or invalid digest metadata fails closed.
- The exact LLVM version is written into the vcpkg ABI inputs, preventing
  packages built with different clang-cl versions from sharing an ABI cache.
- The portable ZIP and installer include `BUILD-METADATA.json`, recording the
  WebKit SHA/cutoff, CEF version, MSVC toolset, LLVM/Clang version, source build
  commit, and Actions run ID.

## Activation note

GitHub scheduled workflows run only from the repository's default branch.
The schedule is present on this working branch for review and will become an
active daily schedule after this workflow is merged into the default branch.
