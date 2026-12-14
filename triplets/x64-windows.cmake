# Overlay of the builtin x64-windows triplet, which forces MSVC_VERSION to be
# used. Without this, vcpkg's own vcvarsall discovery picks the newest
# installed toolset.
include("${CMAKE_CURRENT_LIST_DIR}/../external/vcpkg/triplets/x64-windows.cmake")

# Orion's Windows CI builds and packages Release-Packaged only. Do not build
# unused Debug variants of WebKit and its dependencies: Skia's Windows GN
# Debug objects use _ITERATOR_DEBUG_LEVEL=0 while vcpkg WOFF2 Debug objects
# use level 2, causing WebKit2.dll's final Debug link to fail. Release remains
# a normal, fully optimized x64 build with matching dependency ABIs.
set(VCPKG_BUILD_TYPE release)

file(READ "${CMAKE_CURRENT_LIST_DIR}/../MSVC_VERSION" ORION_MSVC_VERSION)
string(STRIP "${ORION_MSVC_VERSION}" ORION_MSVC_VERSION)
set(VCPKG_PLATFORM_TOOLSET_VERSION "${ORION_MSVC_VERSION}")

# vcpkg's compiler tracking hashes the cl.exe bytes, and a VS update might
# replace them inside the pinned toolset directory without renaming it (the
# toolset's "servicing version", Auxiliary\Microsoft.VC.ServicingVersion*.props).
# Hash the pin instead, so ABI hashes change only on MSVC_VERSION bumps.
set(VCPKG_DISABLE_COMPILER_TRACKING ON)
set(VCPKG_HASH_ADDITIONAL_FILES
    "${CMAKE_CURRENT_LIST_DIR}/../MSVC_VERSION"
    "${CMAKE_CURRENT_LIST_DIR}/../vcpkg-tools.json"
)
