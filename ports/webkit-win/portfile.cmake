# --- Source acquisition ---
# Public-source WebKit fetching is not implemented yet. The build wrapper
# checks for a pre-provisioned archive and fails clearly when it is
# absent. It must never depend on Kagi's private GCS bucket or credentials.
file(READ "${CMAKE_CURRENT_LIST_DIR}/WEBKIT_REF" WEBKIT_REF)
string(STRIP "${WEBKIT_REF}" WEBKIT_REF)

set(WEBKIT_ARCHIVE "${DOWNLOADS}/webkit-src-${WEBKIT_REF}.tar.zst")
set(WEBKIT_ARCHIVE_SHA256_FILE "${WEBKIT_ARCHIVE}.sha256")
if(NOT EXISTS "${WEBKIT_ARCHIVE}" OR NOT EXISTS "${WEBKIT_ARCHIVE_SHA256_FILE}")
    message(FATAL_ERROR
        "No public WebKit source archive and SHA-256 sidecar for ${WEBKIT_REF}.\n"
        "Public source acquisition and Orion compatibility patches are not "
        "implemented yet; private Kagi GCS archives are not supported.")
endif()

file(STRINGS "${WEBKIT_ARCHIVE_SHA256_FILE}" WEBKIT_ARCHIVE_SHA256 LIMIT_COUNT 1)
string(REGEX MATCH "^[0-9A-Fa-f]+" WEBKIT_ARCHIVE_SHA256 "${WEBKIT_ARCHIVE_SHA256}")
string(LENGTH "${WEBKIT_ARCHIVE_SHA256}" WEBKIT_ARCHIVE_SHA256_LENGTH)
if(NOT WEBKIT_ARCHIVE_SHA256_LENGTH EQUAL 64)
    message(FATAL_ERROR "Invalid SHA-256 sidecar: ${WEBKIT_ARCHIVE_SHA256_FILE}")
endif()
file(SHA256 "${WEBKIT_ARCHIVE}" WEBKIT_ACTUAL_SHA256)
string(TOLOWER "${WEBKIT_ARCHIVE_SHA256}" WEBKIT_ARCHIVE_SHA256)
if(NOT WEBKIT_ACTUAL_SHA256 STREQUAL WEBKIT_ARCHIVE_SHA256)
    message(FATAL_ERROR "WebKit source archive SHA-256 mismatch for ${WEBKIT_ARCHIVE}")
endif()

vcpkg_extract_source_archive(SOURCE_PATH
    ARCHIVE "${WEBKIT_ARCHIVE}"
    SOURCE_BASE "${WEBKIT_REF}"
)

# WebKit requires Perl during the build (code generation scripts)
vcpkg_find_acquire_program(PERL)
get_filename_component(PERL_DIR "${PERL}" DIRECTORY)
vcpkg_add_to_path("${PERL_DIR}")

vcpkg_find_acquire_program(PYTHON3)
get_filename_component(PYTHON3_DIR "${PYTHON3}" DIRECTORY)
vcpkg_add_to_path("${PYTHON3_DIR}")

vcpkg_find_acquire_program(RUBY)
get_filename_component(RUBY_DIR "${RUBY}" DIRECTORY)
vcpkg_add_to_path("${RUBY_DIR}")

vcpkg_find_acquire_program(GPERF)
get_filename_component(GPERF_DIR "${GPERF}" DIRECTORY)
vcpkg_add_to_path("${GPERF_DIR}")

# WebKit on Windows requires clang-cl. Use the pinned version from
# vcpkg-tools.json instead of the VS-bundled one.
# Clang 21+ has a mangling regression that breaks WebKit:
# https://github.com/llvm/llvm-project/issues/191588
set(_tools_json "${CMAKE_CURRENT_LIST_DIR}/../../vcpkg-tools.json")
execute_process(
    COMMAND "${DOWNLOADS}/../vcpkg.exe" fetch clang-cl "--z-tool-data-file=${_tools_json}"
    OUTPUT_VARIABLE _clang_cl_output
    OUTPUT_STRIP_TRAILING_WHITESPACE
    RESULT_VARIABLE _fetch_result
)
if(NOT _fetch_result EQUAL 0)
    message(FATAL_ERROR "Failed to fetch pinned clang-cl via vcpkg.")
endif()
# vcpkg fetch prints the path on the last line
string(REGEX MATCH "[^\n]+$" CLANG_CL "${_clang_cl_output}")
get_filename_component(CLANG_CL_DIR "${CLANG_CL}" DIRECTORY)
vcpkg_add_to_path(PREPEND "${CLANG_CL_DIR}")
set(ENV{CC} "${CLANG_CL}")
set(ENV{CXX} "${CLANG_CL}")

# Tool paths (portfile-specific — tools come from vcpkg_find_acquire_program)
set(TOOL_OPTIONS
    "-DRuby_EXECUTABLE=${RUBY}"
    "-DGPERF_EXECUTABLE=${GPERF}"
)

# --- Configure + Build ---
# Debugger source paths: remap absolute paths in PDBs to repo-relative paths
# so the VS debugger can find WebKit source regardless of clone location.
file(RELATIVE_PATH _src_rel "${CURRENT_BUILDTREES_DIR}" "${SOURCE_PATH}")
string(APPEND VCPKG_CXX_FLAGS " /clang:-fdebug-prefix-map=${SOURCE_PATH}=../../${_src_rel}")
string(APPEND VCPKG_C_FLAGS " /clang:-fdebug-prefix-map=${SOURCE_PATH}=../../${_src_rel}")

vcpkg_cmake_configure(
    SOURCE_PATH "${SOURCE_PATH}"
    OPTIONS -C "${CMAKE_CURRENT_LIST_DIR}/webkit-options.cmake" ${TOOL_OPTIONS}
    MAYBE_UNUSED_VARIABLES CMAKE_NINJA_FORCE_RESPONSE_FILE
)

vcpkg_cmake_build()

set(REL_BUILD_DIR "${CURRENT_BUILDTREES_DIR}/${TARGET_TRIPLET}-rel")
set(DBG_BUILD_DIR "${CURRENT_BUILDTREES_DIR}/${TARGET_TRIPLET}-dbg")

# Validate only the configurations requested by the active triplet.
# A debug-only triplet must not be rejected for lacking Release outputs.
if(NOT DEFINED VCPKG_BUILD_TYPE OR VCPKG_BUILD_TYPE STREQUAL "release")
    set(_required_rel_files
        "${REL_BUILD_DIR}/bin/WebKit2.dll"
        "${REL_BUILD_DIR}/bin/JavaScriptCore.dll"
        "${REL_BUILD_DIR}/bin/WebKitWebProcess.exe"
        "${REL_BUILD_DIR}/bin/WebKitNetworkProcess.exe"
        "${REL_BUILD_DIR}/bin/WebKitGPUProcess.exe"
        "${REL_BUILD_DIR}/lib/WebKit2.lib"
        "${REL_BUILD_DIR}/lib/JavaScriptCore.lib"
    )
    foreach(_required_file IN LISTS _required_rel_files)
        if(NOT EXISTS "${_required_file}")
            message(FATAL_ERROR "Required Orion WebKit Release artifact is missing: ${_required_file}")
        endif()
    endforeach()
    if(NOT IS_DIRECTORY "${REL_BUILD_DIR}/bin/WebKit.resources")
        message(FATAL_ERROR "Required WebKit Release resources are missing: ${REL_BUILD_DIR}/bin/WebKit.resources")
    endif()
    file(GLOB_RECURSE _webkit_release_resource_files LIST_DIRECTORIES false "${REL_BUILD_DIR}/bin/WebKit.resources/*")
    if(NOT _webkit_release_resource_files)
        message(FATAL_ERROR "WebKit Release resources directory is empty: ${REL_BUILD_DIR}/bin/WebKit.resources")
    endif()
endif()

if(NOT DEFINED VCPKG_BUILD_TYPE OR VCPKG_BUILD_TYPE STREQUAL "debug")
    set(_required_dbg_files
        "${DBG_BUILD_DIR}/bin/WebKit2.dll"
        "${DBG_BUILD_DIR}/bin/JavaScriptCore.dll"
        "${DBG_BUILD_DIR}/bin/WebKitWebProcess.exe"
        "${DBG_BUILD_DIR}/bin/WebKitNetworkProcess.exe"
        "${DBG_BUILD_DIR}/bin/WebKitGPUProcess.exe"
        "${DBG_BUILD_DIR}/lib/WebKit2.lib"
        "${DBG_BUILD_DIR}/lib/JavaScriptCore.lib"
    )
    foreach(_required_file IN LISTS _required_dbg_files)
        if(NOT EXISTS "${_required_file}")
            message(FATAL_ERROR "Required Orion WebKit Debug artifact is missing: ${_required_file}")
        endif()
    endforeach()
    if(VCPKG_BUILD_TYPE STREQUAL "debug")
        if(NOT IS_DIRECTORY "${DBG_BUILD_DIR}/bin/WebKit.resources")
            message(FATAL_ERROR "Required WebKit Debug resources are missing: ${DBG_BUILD_DIR}/bin/WebKit.resources")
        endif()
        file(GLOB_RECURSE _webkit_debug_resource_files LIST_DIRECTORIES false "${DBG_BUILD_DIR}/bin/WebKit.resources/*")
        if(NOT _webkit_debug_resource_files)
            message(FATAL_ERROR "WebKit Debug resources directory is empty: ${DBG_BUILD_DIR}/bin/WebKit.resources")
        endif()
    endif()
endif()

# --- Manual install (WebKit has no install() targets on Windows) ---
# Allow EXEs in bin/ — WebKit child processes (WebProcess, NetworkProcess,
# GPUProcess) must be alongside DLLs at runtime.
set(VCPKG_POLICY_ALLOW_EXES_IN_BIN enabled)

# Exclude dependency DLLs (brotli, curl, icu, etc.) that CMake copies into
# bin/ for in-tree execution.  Those are installed by their own vcpkg ports;
# globbing *.dll causes file conflicts.  Filter by comparing against DLLs
# already installed by dependencies in CURRENT_INSTALLED_DIR.
file(GLOB _dep_dlls "${CURRENT_INSTALLED_DIR}/bin/*.dll")
set(_dep_dll_names "")
foreach(_dep ${_dep_dlls})
    get_filename_component(_name ${_dep} NAME)
    list(APPEND _dep_dll_names ${_name})
endforeach()

# Release binaries
if(NOT DEFINED VCPKG_BUILD_TYPE OR VCPKG_BUILD_TYPE STREQUAL "release")
    # DLLs — only WebKit's own (exclude dependency DLLs)
    file(GLOB _all_rel_dlls "${REL_BUILD_DIR}/bin/*.dll")
    set(release_dlls "")
    foreach(_dll ${_all_rel_dlls})
        get_filename_component(_name ${_dll} NAME)
        if(NOT _name IN_LIST _dep_dll_names)
            list(APPEND release_dlls ${_dll})
        endif()
    endforeach()
    if(release_dlls)
        file(INSTALL ${release_dlls} DESTINATION "${CURRENT_PACKAGES_DIR}/bin")
    endif()

    # EXEs (WebProcess, NetworkProcess, GPUProcess, MiniBrowser, etc.)
    file(GLOB release_exes "${REL_BUILD_DIR}/bin/*.exe")
    if(release_exes)
        file(INSTALL ${release_exes} DESTINATION "${CURRENT_PACKAGES_DIR}/bin")
    endif()

    # Import libraries
    file(GLOB release_libs "${REL_BUILD_DIR}/lib/*.lib")
    if(release_libs)
        file(INSTALL ${release_libs} DESTINATION "${CURRENT_PACKAGES_DIR}/lib")
    endif()

    # PDB files
    file(GLOB release_pdbs_bin "${REL_BUILD_DIR}/bin/*.pdb")
    file(GLOB release_pdbs_lib "${REL_BUILD_DIR}/lib/*.pdb")
    if(release_pdbs_bin)
        file(INSTALL ${release_pdbs_bin} DESTINATION "${CURRENT_PACKAGES_DIR}/bin")
    endif()
    if(release_pdbs_lib)
        file(INSTALL ${release_pdbs_lib} DESTINATION "${CURRENT_PACKAGES_DIR}/lib")
    endif()

    # Resources
    file(INSTALL "${REL_BUILD_DIR}/bin/WebKit.resources/"
         DESTINATION "${CURRENT_PACKAGES_DIR}/share/webkit/WebKit.resources")
endif()

# Debug binaries
if(NOT DEFINED VCPKG_BUILD_TYPE OR VCPKG_BUILD_TYPE STREQUAL "debug")
    # DLLs — only WebKit's own (exclude dependency DLLs)
    file(GLOB _dep_dbg_dlls "${CURRENT_INSTALLED_DIR}/debug/bin/*.dll")
    set(_dep_dbg_dll_names "")
    foreach(_dep ${_dep_dbg_dlls})
        get_filename_component(_name ${_dep} NAME)
        list(APPEND _dep_dbg_dll_names ${_name})
    endforeach()
    file(GLOB _all_dbg_dlls "${DBG_BUILD_DIR}/bin/*.dll")
    set(debug_dlls "")
    foreach(_dll ${_all_dbg_dlls})
        get_filename_component(_name ${_dll} NAME)
        if(NOT _name IN_LIST _dep_dbg_dll_names)
            list(APPEND debug_dlls ${_dll})
        endif()
    endforeach()
    if(debug_dlls)
        file(INSTALL ${debug_dlls} DESTINATION "${CURRENT_PACKAGES_DIR}/debug/bin")
    endif()

    file(GLOB debug_exes "${DBG_BUILD_DIR}/bin/*.exe")
    if(debug_exes)
        file(INSTALL ${debug_exes} DESTINATION "${CURRENT_PACKAGES_DIR}/debug/bin")
    endif()

    file(GLOB debug_libs "${DBG_BUILD_DIR}/lib/*.lib")
    if(debug_libs)
        file(INSTALL ${debug_libs} DESTINATION "${CURRENT_PACKAGES_DIR}/debug/lib")
    endif()

    file(GLOB debug_pdbs_bin "${DBG_BUILD_DIR}/bin/*.pdb")
    file(GLOB debug_pdbs_lib "${DBG_BUILD_DIR}/lib/*.pdb")
    if(debug_pdbs_bin)
        file(INSTALL ${debug_pdbs_bin} DESTINATION "${CURRENT_PACKAGES_DIR}/debug/bin")
    endif()
    if(debug_pdbs_lib)
        file(INSTALL ${debug_pdbs_lib} DESTINATION "${CURRENT_PACKAGES_DIR}/debug/lib")
    endif()

    if(VCPKG_BUILD_TYPE STREQUAL "debug")
        file(INSTALL "${DBG_BUILD_DIR}/bin/WebKit.resources/"
             DESTINATION "${CURRENT_PACKAGES_DIR}/share/webkit/WebKit.resources")
    endif()
endif()

# Headers (from release build; both configs share the same public API)
set(HEADER_BUILD_DIR "${REL_BUILD_DIR}")
if(DEFINED VCPKG_BUILD_TYPE AND VCPKG_BUILD_TYPE STREQUAL "debug")
    set(HEADER_BUILD_DIR "${DBG_BUILD_DIR}")
endif()

file(INSTALL "${HEADER_BUILD_DIR}/JavaScriptCore/Headers/"
     DESTINATION "${CURRENT_PACKAGES_DIR}/include")
file(INSTALL "${HEADER_BUILD_DIR}/bmalloc/Headers/"
     DESTINATION "${CURRENT_PACKAGES_DIR}/include")
file(INSTALL "${HEADER_BUILD_DIR}/WebCore/PrivateHeaders/"
     DESTINATION "${CURRENT_PACKAGES_DIR}/include")
file(INSTALL "${HEADER_BUILD_DIR}/WTF/Headers/"
     DESTINATION "${CURRENT_PACKAGES_DIR}/include")
file(INSTALL "${HEADER_BUILD_DIR}/WebKit/Headers/"
     DESTINATION "${CURRENT_PACKAGES_DIR}/include")

set(VCPKG_POLICY_SKIP_COPYRIGHT_CHECK enabled)
