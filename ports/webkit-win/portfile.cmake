# --- Public source acquisition ---
# Resolve paths explicitly instead of depending on undocumented portfile variables.
# The workflow caches vcpkg downloads at <repository>/external/vcpkg/downloads.
get_filename_component(
    DOWNLOADS
    "${CMAKE_CURRENT_LIST_DIR}/../../external/vcpkg/downloads"
    ABSOLUTE
)
file(TO_CMAKE_PATH "${DOWNLOADS}" DOWNLOADS)

# fetch_webkit_src.py.cmd checks out and verifies this exact upstream commit.
# SOURCE_PATH is consumed by vcpkg_cmake_configure() and the build-directory
# calculations below; it must point to the verified checkout.
# fetch_webkit_src.py.cmd checks out this exact upstream Git commit and
# verifies HEAD before vcpkg starts. Git object IDs provide the source pin;
# no private Kagi archive or credential is used.
file(READ "${CMAKE_CURRENT_LIST_DIR}/WEBKIT_REF" WEBKIT_REF)
string(STRIP "${WEBKIT_REF}" WEBKIT_REF)
set(WEBKIT_SOURCE_DIR "${DOWNLOADS}/webkit-src-${WEBKIT_REF}")
set(WEBKIT_VERIFIED_STAMP "${DOWNLOADS}/webkit-src-${WEBKIT_REF}.orion-verified")
if(NOT IS_DIRECTORY "${WEBKIT_SOURCE_DIR}/.git")
    message(FATAL_ERROR
        "Verified public WebKit checkout is missing: ${WEBKIT_SOURCE_DIR}.\n"
        "Run scripts/fetch_webkit_src.py.cmd before installing this port.")
endif()
if(NOT EXISTS "${WEBKIT_VERIFIED_STAMP}")
    message(FATAL_ERROR
        "Verified WebKit revision stamp is missing: ${WEBKIT_VERIFIED_STAMP}.\n"
        "Run scripts/fetch_webkit_src.py.cmd before installing this port.")
endif()
set(SOURCE_PATH "${WEBKIT_SOURCE_DIR}")

# The compiler identity is recorded in files by setup_llvm_clang.ps1.
# vcpkg evaluates portfiles in its own CMake process; reading the verified
# files avoids relying on environment-variable propagation into that process.
set(CLANG_PATH_FILE "${DOWNLOADS}/orion-clang-path.txt")
set(CLANG_VERSION_FILE "${DOWNLOADS}/orion-clang-version.txt")
if(NOT EXISTS "${CLANG_PATH_FILE}" OR NOT EXISTS "${CLANG_VERSION_FILE}")
    message(FATAL_ERROR
        "Verified LLVM compiler identity files are missing. "
        "Run scripts/setup_llvm_clang.ps1 before vcpkg install.")
endif()
file(READ "${CLANG_PATH_FILE}" CLANG_CL)
file(READ "${CLANG_VERSION_FILE}" EXPECTED_CLANG_VERSION)
string(STRIP "${CLANG_CL}" CLANG_CL)
string(STRIP "${EXPECTED_CLANG_VERSION}" EXPECTED_CLANG_VERSION)
if(CLANG_CL STREQUAL "" OR NOT EXISTS "${CLANG_CL}")
    message(FATAL_ERROR "Verified LLVM clang-cl executable is missing: '${CLANG_CL}'")
endif()
if(NOT EXPECTED_CLANG_VERSION MATCHES "^[0-9]+[.][0-9]+[.][0-9]+$")
    message(FATAL_ERROR "Invalid recorded LLVM compiler version: '${EXPECTED_CLANG_VERSION}'")
endif()
execute_process(
    COMMAND "${CLANG_CL}" --version
    OUTPUT_VARIABLE _clang_version_output
    ERROR_VARIABLE _clang_version_error
    RESULT_VARIABLE _clang_version_result
)
if(NOT _clang_version_result EQUAL 0)
    message(FATAL_ERROR "Unable to execute selected clang-cl: ${_clang_version_error}")
endif()
if(NOT _clang_version_output MATCHES "clang version ([0-9]+[.][0-9]+[.][0-9]+)")
    message(FATAL_ERROR "Unable to parse selected clang-cl version: ${_clang_version_output}")
endif()
set(_actual_clang_version "${CMAKE_MATCH_1}")
if(NOT _actual_clang_version STREQUAL EXPECTED_CLANG_VERSION)
    message(FATAL_ERROR
        "clang-cl version mismatch: expected ${EXPECTED_CLANG_VERSION}, "
        "actual ${_actual_clang_version}.")
endif()
if(_actual_clang_version VERSION_LESS "22.0.0")
    message(FATAL_ERROR
        "MSVC 14.52 requires Clang 22 or newer; found ${_actual_clang_version}.")
endif()
get_filename_component(CLANG_CL_DIR "${CLANG_CL}" DIRECTORY)
vcpkg_add_to_path(PREPEND "${CLANG_CL_DIR}")
set(ENV{CC} "${CLANG_CL}")
set(ENV{CXX} "${CLANG_CL}")
message(STATUS "Verified WebKit clang-cl: ${_actual_clang_version} (${CLANG_CL})")

# WebKit host tools. Ruby is provisioned by ruby/setup-ruby in the
# Windows workflow; gperf is acquired and cached by vcpkg.
# Read the exact Ruby executable path recorded by the workflow.
# vcpkg evaluates this portfile in an isolated CMake process; a file is
# reliable across PowerShell -> Bash -> cmd -> vcpkg -> CMake boundaries.
set(RUBY_PATH_FILE "${DOWNLOADS}/orion-ruby-path.txt")
if(NOT EXISTS "${RUBY_PATH_FILE}")
    message(FATAL_ERROR
        "Verified Ruby path file is missing: ${RUBY_PATH_FILE}. "
        "Run the 'Verify WebKit host tools' workflow step before vcpkg install.")
endif()
file(READ "${RUBY_PATH_FILE}" RUBY_EXECUTABLE)
string(STRIP "${RUBY_EXECUTABLE}" RUBY_EXECUTABLE)
file(TO_CMAKE_PATH "${RUBY_EXECUTABLE}" RUBY_EXECUTABLE)
if(RUBY_EXECUTABLE STREQUAL "" OR NOT EXISTS "${RUBY_EXECUTABLE}")
    message(FATAL_ERROR
        "The recorded WebKit Ruby executable does not exist: '${RUBY_EXECUTABLE}'")
endif()
execute_process(
    COMMAND "${RUBY_EXECUTABLE}" -e "print RUBY_VERSION"
    OUTPUT_VARIABLE RUBY_VERSION
    ERROR_VARIABLE RUBY_VERSION_ERROR
    RESULT_VARIABLE RUBY_VERSION_RESULT
    OUTPUT_STRIP_TRAILING_WHITESPACE
)
if(NOT RUBY_VERSION_RESULT EQUAL 0 OR RUBY_VERSION STREQUAL "")
    message(FATAL_ERROR
        "Unable to execute WebKit Ruby '${RUBY_EXECUTABLE}': ${RUBY_VERSION_ERROR}")
endif()
if(RUBY_VERSION VERSION_LESS "2.5")
    message(FATAL_ERROR
        "WebKit requires Ruby 2.5 or newer; found ${RUBY_VERSION} at ${RUBY_EXECUTABLE}.")
endif()
get_filename_component(RUBY_DIR "${RUBY_EXECUTABLE}" DIRECTORY)
vcpkg_add_to_path(PREPEND "${RUBY_DIR}")
message(STATUS "Verified WebKit Ruby: ${RUBY_VERSION} (${RUBY_EXECUTABLE})")

# WebKit's Inspector protocol generator invokes Perl from Python subprocesses.
# Keep the verified Strawberry Perl executable available to every build child
# process; the Windows Git Bash system Perl is not a reliable substitute.
set(PERL_PATH_FILE "${DOWNLOADS}/orion-perl-path.txt")
if(NOT EXISTS "${PERL_PATH_FILE}")
    message(FATAL_ERROR
        "Verified Perl path file is missing: ${PERL_PATH_FILE}. "
        "Run the 'Verify WebKit host tools' workflow step before vcpkg install.")
endif()
file(READ "${PERL_PATH_FILE}" PERL_EXECUTABLE)
string(STRIP "${PERL_EXECUTABLE}" PERL_EXECUTABLE)
file(TO_CMAKE_PATH "${PERL_EXECUTABLE}" PERL_EXECUTABLE)
if(PERL_EXECUTABLE STREQUAL "" OR NOT EXISTS "${PERL_EXECUTABLE}")
    message(FATAL_ERROR
        "The recorded WebKit Perl executable does not exist: '${PERL_EXECUTABLE}'")
endif()
execute_process(
    COMMAND "${PERL_EXECUTABLE}" -e "print $^V"
    OUTPUT_VARIABLE PERL_VERSION
    ERROR_VARIABLE PERL_VERSION_ERROR
    RESULT_VARIABLE PERL_VERSION_RESULT
    OUTPUT_STRIP_TRAILING_WHITESPACE
)
if(NOT PERL_VERSION_RESULT EQUAL 0 OR PERL_VERSION STREQUAL "")
    message(FATAL_ERROR
        "Unable to execute WebKit Perl '${PERL_EXECUTABLE}': ${PERL_VERSION_ERROR}")
endif()
get_filename_component(PERL_DIR "${PERL_EXECUTABLE}" DIRECTORY)
vcpkg_add_to_path(PREPEND "${PERL_DIR}")
message(STATUS "Verified WebKit Perl: ${PERL_VERSION} (${PERL_EXECUTABLE})")

vcpkg_find_acquire_program(GPERF)
if(NOT GPERF OR NOT EXISTS "${GPERF}")
    message(FATAL_ERROR "Unable to acquire the gperf executable required by WebKit.")
endif()
get_filename_component(GPERF_DIR "${GPERF}" DIRECTORY)
vcpkg_add_to_path(PREPEND "${GPERF_DIR}")
message(STATUS "Verified WebKit gperf: ${GPERF}")

set(TOOL_OPTIONS
    "-DRUBY_EXECUTABLE=${RUBY_EXECUTABLE}"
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
        "${REL_BUILD_DIR}/bin/MiniBrowserInjectedBundle.dll"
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
        "${DBG_BUILD_DIR}/bin/MiniBrowserInjectedBundle.dll"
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
