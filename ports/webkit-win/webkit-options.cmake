# Shared WebKit build options (cmake initial-cache file).
# Used via "cmake -C <this-file>" by both the vcpkg portfile and
# scripts/wk_local_build.py.cmd.
set(PORT "Win" CACHE STRING "")
set(CMAKE_C_COMPILER "clang-cl" CACHE STRING "")
set(CMAKE_CXX_COMPILER "clang-cl" CACHE STRING "")
set(CMAKE_NINJA_FORCE_RESPONSE_FILE ON CACHE BOOL "")
set(ENABLE_API_TESTS OFF CACHE BOOL "")
set(ENABLE_EXPERIMENTAL_FEATURES ON CACHE BOOL "")
set(ENABLE_MINIBROWSER ON CACHE BOOL "")
set(USE_SKIA ON CACHE BOOL "")
# WebKit native WK_WEB_EXTENSIONS currently selects the GLib/GFile constructor
# on non-Cocoa platforms. The Windows port has no GLib backend, so enabling
# this upstream feature makes WebExtension.h fail to compile (unknown GFile).
# Orion extensions are provided by the core WebExtensions bridge and custom
# URL-scheme handlers, not WebKit's GLib/Cocoa WK_WEB_EXTENSIONS backend.
set(ENABLE_WK_WEB_EXTENSIONS OFF CACHE BOOL "")
set(ENABLE_CONTENT_EXTENSIONS ON CACHE BOOL "")
set(USE_WOFF2 ON CACHE BOOL "")
set(USE_JPEGXL ON CACHE BOOL "")
set(USE_LCMS ON CACHE BOOL "")
set(CCACHE_FOUND "NOTFOUND" CACHE FILEPATH "")
