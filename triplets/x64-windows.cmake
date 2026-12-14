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

# Keep vcpkg's native compiler tracking enabled so each package ABI
# includes the actual cl.exe compiler identity/bytes. The explicit pins below
# are additional inputs, not substitutes for compiler tracking.
set(_orion_clang_version_file "${CMAKE_CURRENT_LIST_DIR}/../external/vcpkg/downloads/orion-clang-version.txt")
if(NOT EXISTS "${_orion_clang_version_file}")
    message(FATAL_ERROR "Verified LLVM version identity is missing: ${_orion_clang_version_file}")
endif()
file(READ "${_orion_clang_version_file}" ORION_CLANG_VERSION)
string(STRIP "${ORION_CLANG_VERSION}" ORION_CLANG_VERSION)
if(ORION_CLANG_VERSION VERSION_LESS "22.0.0")
    message(FATAL_ERROR "WebKit requires Clang 22 or newer; found ${ORION_CLANG_VERSION}")
endif()

set(VCPKG_HASH_ADDITIONAL_FILES
    "${CMAKE_CURRENT_LIST_DIR}/../MSVC_VERSION"
    "${CMAKE_CURRENT_LIST_DIR}/../vcpkg-tools.json"
    "${_orion_clang_version_file}"
)
