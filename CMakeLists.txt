cmake_minimum_required(VERSION 3.24)
if(POLICY CMP0141)
    cmake_policy(SET CMP0141 NEW)
endif()

# macOS 最低支持版本。不显式指定时 CMake 取构建机的系统版本，编出来的 App 只能在同版本及以上运行；
# 这里与 Qt 6.8 官方预编译包一致（macOS 12）。必须在 project() 之前设定才生效，其他平台忽略此变量。
set(CMAKE_OSX_DEPLOYMENT_TARGET "12.0" CACHE STRING "macOS 最低支持版本")

project(MiaoPic VERSION 1.1.0 LANGUAGES CXX)

set(CMAKE_CXX_STANDARD 20)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_CXX_EXTENSIONS OFF)

option(MIAOPIC_BUILD_TESTS "Build MiaoPic Qt C++ unit tests" ON)
option(MIAOPIC_SKIP_CARGO_BUILD "Skip invoking cargo build for miaopic-ffi" OFF)
option(MIAOPIC_DEPLOY_QT "Run windeployqt on MiaoPic.exe after build (Windows)" OFF)

# 允许在未配置 QT_ROOT 时回退到本机标准 Qt 6.8.3 路径
if(EXISTS "C:/Qt/6.8.3/msvc2022_64")
    list(APPEND CMAKE_PREFIX_PATH "C:/Qt/6.8.3/msvc2022_64")
endif()

# ---- Rust FFI (miaopic-ffi cdylib) 编排 ----
find_program(CARGO_EXECUTABLE cargo REQUIRED)

get_property(MIAOPIC_IS_MULTI_CONFIG GLOBAL PROPERTY GENERATOR_IS_MULTI_CONFIG)
set(MIAOPIC_FFI_INCLUDE_DIR "${CMAKE_CURRENT_SOURCE_DIR}/crates/miaopic-ffi/include")
set(MIAOPIC_FFI_HEADER "${MIAOPIC_FFI_INCLUDE_DIR}/miaopic_ffi.h")

if(WIN32)
    set(_miaopic_ffi_dll_name "miaopic_ffi.dll")
    set(_miaopic_ffi_implib_name "miaopic_ffi.dll.lib")
    set(_miaopic_mcp_name "miaopic-mcp.exe")
    set(_miaopic_ai_worker_name "miaopic-ai-worker.exe")
else()
    set(_miaopic_ffi_dll_name "libmiaopic_ffi${CMAKE_SHARED_LIBRARY_SUFFIX}")
    set(_miaopic_ffi_implib_name "${_miaopic_ffi_dll_name}")
    set(_miaopic_mcp_name "miaopic-mcp")
    set(_miaopic_ai_worker_name "miaopic-ai-worker")
endif()

if(MIAOPIC_IS_MULTI_CONFIG)
    set(_miaopic_is_rust_release "$<OR:$<CONFIG:Release>,$<CONFIG:RelWithDebInfo>,$<CONFIG:MinSizeRel>>")
    set(MIAOPIC_RUST_PROFILE_DIR "$<IF:${_miaopic_is_rust_release},release,debug>")
    set(MIAOPIC_CARGO_PROFILE_ARGS "$<${_miaopic_is_rust_release}:--release>")
    set(_miaopic_rust_profile_label "multi-config")
else()
    if(CMAKE_BUILD_TYPE STREQUAL "Release" OR CMAKE_BUILD_TYPE STREQUAL "RelWithDebInfo" OR CMAKE_BUILD_TYPE STREQUAL "MinSizeRel")
        set(MIAOPIC_RUST_PROFILE_DIR "release")
        set(MIAOPIC_CARGO_PROFILE_ARGS "--release")
    else()
        set(MIAOPIC_RUST_PROFILE_DIR "debug")
        set(MIAOPIC_CARGO_PROFILE_ARGS "")
    endif()
    set(_miaopic_rust_profile_label "${MIAOPIC_RUST_PROFILE_DIR}")
endif()

set(MIAOPIC_RUST_TARGET_DIR "${CMAKE_CURRENT_SOURCE_DIR}/target/${MIAOPIC_RUST_PROFILE_DIR}")
set(MIAOPIC_FFI_DLL "${MIAOPIC_RUST_TARGET_DIR}/${_miaopic_ffi_dll_name}")
set(MIAOPIC_FFI_IMPLIB "${MIAOPIC_RUST_TARGET_DIR}/${_miaopic_ffi_implib_name}")
set(MIAOPIC_MCP_BRIDGE "${MIAOPIC_RUST_TARGET_DIR}/${_miaopic_mcp_name}")
set(MIAOPIC_AI_WORKER "${MIAOPIC_RUST_TARGET_DIR}/${_miaopic_ai_worker_name}")

file(MAKE_DIRECTORY "${MIAOPIC_FFI_INCLUDE_DIR}")

set(MIAOPIC_CARGO_EXTRA_ARGS "")
get_filename_component(_repo_root "${CMAKE_CURRENT_SOURCE_DIR}/.." ABSOLUTE)
set(_local_cargo_vendor "${_repo_root}/.cargo-vendor")
if(EXISTS "${_local_cargo_vendor}" AND NOT DEFINED ENV{MIAOPIC_NO_VENDOR})
    list(APPEND MIAOPIC_CARGO_EXTRA_ARGS
        --config "source.crates-io.replace-with='vendored-sources'"
        --config "source.vendored-sources.directory='${_local_cargo_vendor}'"
    )
endif()

# 非 Windows 平台没有独立的导入库（implib 与动态库是同一个文件），
# 同一路径在 BYPRODUCTS 里出现两次会被 Ninja 判为「重复输出」而拒绝生成，先去重。
set(_miaopic_ffi_byproducts
    "${MIAOPIC_FFI_DLL}" "${MIAOPIC_FFI_IMPLIB}" "${MIAOPIC_FFI_HEADER}" "${MIAOPIC_MCP_BRIDGE}" "${MIAOPIC_AI_WORKER}"
)
list(REMOVE_DUPLICATES _miaopic_ffi_byproducts)

if(NOT MIAOPIC_SKIP_CARGO_BUILD)
    add_custom_target(miaopic_ffi_build ALL
        COMMAND "${CARGO_EXECUTABLE}" build -p miaopic-ffi -p miaopic-mcp -p miaopic-ai-worker ${MIAOPIC_CARGO_PROFILE_ARGS} ${MIAOPIC_CARGO_EXTRA_ARGS}
        WORKING_DIRECTORY "${CMAKE_CURRENT_SOURCE_DIR}"
        BYPRODUCTS ${_miaopic_ffi_byproducts}
        COMMENT "Building Rust FFI library, MCP bridge & local AI worker (${_miaopic_rust_profile_label})"
        COMMAND_EXPAND_LISTS
        USES_TERMINAL
    )
else()
    add_custom_target(miaopic_ffi_build)
endif()

add_library(miaopic_ffi SHARED IMPORTED GLOBAL)
if(MIAOPIC_IS_MULTI_CONFIG)
    set(_miaopic_rust_debug_dir "${CMAKE_CURRENT_SOURCE_DIR}/target/debug")
    set(_miaopic_rust_release_dir "${CMAKE_CURRENT_SOURCE_DIR}/target/release")
    set_target_properties(miaopic_ffi PROPERTIES
        IMPORTED_CONFIGURATIONS "DEBUG;RELEASE;RELWITHDEBINFO;MINSIZEREL"
        IMPORTED_LOCATION "${_miaopic_rust_debug_dir}/${_miaopic_ffi_dll_name}"
        IMPORTED_IMPLIB "${_miaopic_rust_debug_dir}/${_miaopic_ffi_implib_name}"
        IMPORTED_LOCATION_DEBUG "${_miaopic_rust_debug_dir}/${_miaopic_ffi_dll_name}"
        IMPORTED_IMPLIB_DEBUG "${_miaopic_rust_debug_dir}/${_miaopic_ffi_implib_name}"
        IMPORTED_LOCATION_MINSIZEREL "${_miaopic_rust_release_dir}/${_miaopic_ffi_dll_name}"
        IMPORTED_IMPLIB_MINSIZEREL "${_miaopic_rust_release_dir}/${_miaopic_ffi_implib_name}"
        IMPORTED_LOCATION_RELEASE "${_miaopic_rust_release_dir}/${_miaopic_ffi_dll_name}"
        IMPORTED_IMPLIB_RELEASE "${_miaopic_rust_release_dir}/${_miaopic_ffi_implib_name}"
        IMPORTED_LOCATION_RELWITHDEBINFO "${_miaopic_rust_release_dir}/${_miaopic_ffi_dll_name}"
        IMPORTED_IMPLIB_RELWITHDEBINFO "${_miaopic_rust_release_dir}/${_miaopic_ffi_implib_name}"
        INTERFACE_INCLUDE_DIRECTORIES "${MIAOPIC_FFI_INCLUDE_DIR}"
    )
else()
    set_target_properties(miaopic_ffi PROPERTIES
        IMPORTED_LOCATION "${MIAOPIC_FFI_DLL}"
        IMPORTED_IMPLIB "${MIAOPIC_FFI_IMPLIB}"
        INTERFACE_INCLUDE_DIRECTORIES "${MIAOPIC_FFI_INCLUDE_DIR}"
    )
endif()
add_dependencies(miaopic_ffi miaopic_ffi_build)

if(MIAOPIC_BUILD_TESTS)
    enable_testing()
endif()

add_subdirectory(apps/desktop-qt)
