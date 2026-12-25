# Build the source WebView.  The Android build consumes a platform-signed APK,
# not Chromium's test signature.  SYNC updates the checkout to the latest
# source; UPDATE_DEPOT updates depot_tools; both are off only for a pinned tree.
foreach(var SRC DEPOT STAGE AOSP JOBS PATCH SYNC UPDATE_DEPOT JAVA JAVA_HOME MCPU DEPS)
  if(NOT DEFINED ${var})
    message(FATAL_ERROR "build_chromium.cmake: ${var} is required")
  endif()
endforeach()
if(NOT EXISTS "${JAVA}")
  message(FATAL_ERROR "build_chromium.cmake: JAVA does not exist: ${JAVA}")
endif()

file(MAKE_DIRECTORY "${DEPS}/home" "${DEPS}/cache")
set(cmake_env "${CMAKE_COMMAND}" -E env "HOME=${DEPS}/home"
    "XDG_CACHE_HOME=${DEPS}/cache")
if(NOT EXISTS "${DEPOT}/gclient" OR NOT EXISTS "${DEPOT}/fetch")
  message(FATAL_ERROR "build_chromium.cmake: depot_tools at ${DEPOT} is incomplete")
endif()
if(UPDATE_DEPOT AND EXISTS "${DEPOT}/.git")
  execute_process(COMMAND ${cmake_env} git -C "${DEPOT}" pull --ff-only RESULT_VARIABLE rc)
  if(NOT rc EQUAL 0)
    message(FATAL_ERROR "build_chromium.cmake: cannot update depot_tools")
  endif()
endif()

get_filename_component(chromium "${SRC}" DIRECTORY)
if(NOT EXISTS "${SRC}/.git")
  if(NOT SYNC)
    message(FATAL_ERROR "build_chromium.cmake: ${SRC} is missing and CHROMIUM_GIT is off")
  endif()
  file(MAKE_DIRECTORY "${chromium}")
  execute_process(COMMAND ${cmake_env} git config --global user.name "LineageOS TV build"
                  RESULT_VARIABLE rc)
  execute_process(COMMAND ${cmake_env} git config --global user.email "build@invalid"
                  RESULT_VARIABLE rc)
  execute_process(COMMAND ${cmake_env} "PATH=${DEPOT}:$ENV{PATH}"
    "DEPOT_TOOLS_UPDATE=0" bash -c "cd '${chromium}' && fetch --nohooks --no-history android"
    RESULT_VARIABLE rc)
  if(NOT rc EQUAL 0)
    message(FATAL_ERROR "build_chromium.cmake: fetch android failed")
  endif()
endif()

# Official Android builds apply V8 builtins PGO profiles.  gclient downloads
# them only when checkout_pgo_profiles is enabled in the solution's custom_vars.
set(gclient_file "${chromium}/.gclient")
if(NOT EXISTS "${gclient_file}")
  message(FATAL_ERROR "build_chromium.cmake: ${gclient_file} is missing")
endif()
file(READ "${gclient_file}" gclient_config)
if(NOT gclient_config MATCHES "\"checkout_pgo_profiles\"")
  string(REPLACE "\"custom_vars\": {}"
    "\"custom_vars\": {\"checkout_pgo_profiles\": True}"
    gclient_config "${gclient_config}")
  if(NOT gclient_config MATCHES "\"checkout_pgo_profiles\"")
    message(FATAL_ERROR "build_chromium.cmake: cannot enable checkout_pgo_profiles in ${gclient_file}")
  endif()
  file(WRITE "${gclient_file}" "${gclient_config}")
endif()

if(SYNC)
  execute_process(COMMAND ${cmake_env} "PATH=${DEPOT}:$ENV{PATH}"
    "DEPOT_TOOLS_UPDATE=0" gclient sync --no-history --nohooks -j${JOBS}
    WORKING_DIRECTORY "${SRC}" RESULT_VARIABLE rc)
  if(NOT rc EQUAL 0)
    message(FATAL_ERROR "build_chromium.cmake: gclient sync failed")
  endif()
  execute_process(COMMAND ${cmake_env} "PATH=${DEPOT}:$ENV{PATH}"
    "DEPOT_TOOLS_UPDATE=0" gclient runhooks WORKING_DIRECTORY "${SRC}"
    RESULT_VARIABLE rc)
  if(NOT rc EQUAL 0)
    message(FATAL_ERROR "build_chromium.cmake: gclient runhooks failed")
  endif()
endif()

# A previous run may have left an older version of this patch in the tree.
# Restore every file the patch names so the set always applies to the
# revision that gclient just synced.
file(STRINGS "${PATCH}" patched_files REGEX "^\\+\\+\\+ b/")
foreach(line IN LISTS patched_files)
  string(REGEX REPLACE "^\\+\\+\\+ b/" "" path "${line}")
  execute_process(COMMAND ${cmake_env} git -C "${SRC}" checkout -- "${path}" RESULT_VARIABLE rc)
  if(NOT rc EQUAL 0)
    message(FATAL_ERROR "build_chromium.cmake: cannot restore ${SRC}/${path}")
  endif()
endforeach()

execute_process(COMMAND ${cmake_env} git -C "${SRC}" apply --reverse --check "${PATCH}"
                RESULT_VARIABLE reverse OUTPUT_QUIET ERROR_QUIET)
if(NOT reverse EQUAL 0)
  execute_process(COMMAND ${cmake_env} git -C "${SRC}" apply "${PATCH}" RESULT_VARIABLE rc)
  if(NOT rc EQUAL 0)
    message(FATAL_ERROR "build_chromium.cmake: cannot apply ${PATCH}")
  endif()
endif()

set(gn_args "is_debug=false is_official_build=true is_component_build=false symbol_level=0 use_thin_lto=true target_os=\"android\" target_cpu=\"arm64\" system_webview_package_name=\"com.android.webview\"")
execute_process(COMMAND ${cmake_env} "PATH=${DEPOT}:$ENV{PATH}"
  "DEPOT_TOOLS_UPDATE=0" gn gen out/Default "--args=${gn_args}"
  WORKING_DIRECTORY "${SRC}" RESULT_VARIABLE rc)
if(NOT rc EQUAL 0)
  message(FATAL_ERROR "build_chromium.cmake: gn gen failed")
endif()
file(READ "${SRC}/out/Default/args.gn" gn_args_file)
if(NOT gn_args_file MATCHES "is_debug = false" OR
   NOT gn_args_file MATCHES "is_official_build = true" OR
   NOT gn_args_file MATCHES "use_thin_lto = true" OR
   NOT gn_args_file MATCHES "target_cpu = \"arm64\"" OR
   NOT gn_args_file MATCHES "target_os = \"android\"")
  message(FATAL_ERROR "build_chromium.cmake: the GN args are not an official Android arm64 ThinLTO release")
endif()
set(ninja "${SRC}/third_party/ninja/ninja")
if(NOT EXISTS "${ninja}")
  message(FATAL_ERROR "build_chromium.cmake: ${ninja} is missing")
endif()
set(checker "${CMAKE_CURRENT_LIST_DIR}/../src/build/check_flags.sh")
if(NOT EXISTS "${checker}")
  message(FATAL_ERROR "build_chromium.cmake: ${checker} is missing")
endif()
file(MAKE_DIRECTORY "${STAGE}")
execute_process(
  COMMAND /bin/bash -c
    "set -o pipefail; '${ninja}' -C '${SRC}/out/Default' -t commands system_webview_64_apk | /bin/sh '${checker}' chromium --label build_chromium --mcpu '${MCPU}'"
  OUTPUT_VARIABLE check_out ERROR_VARIABLE check_err RESULT_VARIABLE rc)
if(NOT rc EQUAL 0)
  message(FATAL_ERROR "build_chromium.cmake: compiler flag check failed\n${check_out}${check_err}")
endif()
string(STRIP "${check_out}" check_out)
message(STATUS "${check_out}")

execute_process(COMMAND ${cmake_env} "PATH=${DEPOT}:$ENV{PATH}"
  "DEPOT_TOOLS_UPDATE=0" autoninja -C out/Default -j${JOBS} system_webview_64_apk
  WORKING_DIRECTORY "${SRC}" RESULT_VARIABLE rc)
if(NOT rc EQUAL 0)
  message(FATAL_ERROR "build_chromium.cmake: autoninja failed")
endif()

execute_process(
  COMMAND /bin/sh "${checker}" chromium-rust --root "${SRC}/out/Default/obj" --label build_chromium
  OUTPUT_VARIABLE rust_out ERROR_VARIABLE rust_err RESULT_VARIABLE rc)
if(NOT rc EQUAL 0)
  message(FATAL_ERROR "build_chromium.cmake: Rust flag check failed\n${rust_out}${rust_err}")
endif()
string(STRIP "${rust_out}" rust_out)
message(STATUS "${rust_out}")

file(GLOB apks "${SRC}/out/Default/apks/SystemWebView64.apk")
if(NOT apks)
  message(FATAL_ERROR "build_chromium.cmake: SystemWebView64.apk was not produced")
endif()
list(GET apks 0 apk)

set(security "${AOSP}/build/make/target/product/security")
set(apksigner "${AOSP}/prebuilts/sdk/tools/linux/lib/apksigner.jar")
if(NOT EXISTS "${apksigner}")
  message(FATAL_ERROR "build_chromium.cmake: ${apksigner} is missing")
endif()

set(java_env "PATH=${DEPOT}:$ENV{PATH}")
if(JAVA_HOME)
  list(APPEND java_env "JAVA_HOME=${JAVA_HOME}" "PATH=${JAVA_HOME}/bin:${DEPOT}:$ENV{PATH}")
endif()

file(MAKE_DIRECTORY "${STAGE}")
execute_process(COMMAND "${CMAKE_COMMAND}" -E copy "${apk}"
  "${STAGE}/SystemWebView-unsigned.apk" RESULT_VARIABLE rc)
if(NOT rc EQUAL 0)
  message(FATAL_ERROR "build_chromium.cmake: cannot stage ${apk}")
endif()
execute_process(COMMAND ${cmake_env} ${java_env} "${JAVA}" -jar "${apksigner}" sign
  --key "${security}/platform.pk8" --cert "${security}/platform.x509.pem"
  --out "${STAGE}/SystemWebView.apk" "${STAGE}/SystemWebView-unsigned.apk"
  RESULT_VARIABLE rc)
if(NOT rc EQUAL 0)
  message(FATAL_ERROR "build_chromium.cmake: apksigner failed")
endif()
file(REMOVE "${STAGE}/SystemWebView-unsigned.apk")
execute_process(COMMAND ${cmake_env} ${java_env} "${JAVA}" -jar "${apksigner}" verify --print-certs
  "${STAGE}/SystemWebView.apk" RESULT_VARIABLE rc)
if(NOT rc EQUAL 0)
  message(FATAL_ERROR "build_chromium.cmake: the signed WebView does not verify")
endif()
