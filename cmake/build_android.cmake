# Build the Android partition images inside the LineageOS tree.  AOSP still
# needs its own shell environment (envsetup/lunch/m); everything else here is
# CMake.
foreach(var AOSP OUT LUNCH FALLBACK JOBS MTOOLS KERNEL_OUT WEBVIEW_APK STAMP
            NDK SDK SDK_BIN GRADLE NINJA DEPS JAVA_HOME MCPU TOOLS_PATH)
  if(NOT DEFINED ${var})
    message(FATAL_ERROR "build_android.cmake: ${var} is required")
  endif()
endforeach()
foreach(dir NDK SDK GRADLE JAVA_HOME)
  if(NOT IS_DIRECTORY "${${dir}}")
    message(FATAL_ERROR "build_android.cmake: ${dir} directory is missing: ${${dir}}")
  endif()
endforeach()
if(NOT EXISTS "${NINJA}")
  message(FATAL_ERROR "build_android.cmake: NINJA is missing: ${NINJA}")
endif()
if(NOT EXISTS "${JAVA_HOME}/bin/java")
  message(FATAL_ERROR "build_android.cmake: JAVA_HOME has no bin/java: ${JAVA_HOME}")
endif()
if(NOT EXISTS "${SDK_BIN}/sdkmanager")
  message(FATAL_ERROR "build_android.cmake: SDK_BIN has no sdkmanager: ${SDK_BIN}")
endif()

set(checker "${CMAKE_CURRENT_LIST_DIR}/../src/build/check_flags.sh")
if(NOT EXISTS "${checker}")
  message(FATAL_ERROR "build_android.cmake: ${checker} is missing")
endif()
get_filename_component(webview_abs "${WEBVIEW_APK}" ABSOLUTE)
get_filename_component(aosp_abs "${AOSP}" ABSOLUTE)
file(RELATIVE_PATH WEBVIEW_APK_REL "${aosp_abs}" "${webview_abs}")
file(MAKE_DIRECTORY "${DEPS}/home" "${DEPS}/cache"
     "${DEPS}/gradle-user-home" "${DEPS}/android-user-home")
set(tools_prefix "")
if(NOT TOOLS_PATH STREQUAL "")
  set(tools_prefix "${TOOLS_PATH}:")
endif()
set(anchor_path "${MTOOLS}:${tools_prefix}")

set(setup [=[
set -eo pipefail
cd "@AOSP@"
ulimit -n 65536 2>/dev/null || true
export LC_ALL=C
export OUT_DIR=out
export HOME="@DEPS@/home"
export XDG_CACHE_HOME="@DEPS@/cache"
export GRADLE_USER_HOME="@DEPS@/gradle-user-home"
export ANDROID_USER_HOME="@DEPS@/android-user-home"
export ANDROID_PREFS_ROOT="@DEPS@/android-user-home"
export ANDROID_NDK_HOME="@NDK@"
export ANDROID_NDK_ROOT="@NDK@"
export ANDROID_SDK_ROOT="@SDK@"
export ANDROID_HOME="@SDK@"
export GRADLE_HOME="@GRADLE@"
export PATH="@TOOLS_PREFIX@@GRADLE@/bin:@SDK_BIN@:$PATH"
if [ -n "@JAVA_HOME@" ]; then export JAVA_HOME="@JAVA_HOME@"; fi
export LINEAGEOSTV_KERNEL_OUT="@KERNEL_OUT@"
export LINEAGEOSTV_WEBVIEW_APK="@WEBVIEW_APK@"
export LINEAGEOSTV_WEBVIEW_APK_REL="@WEBVIEW_APK_REL@"
export LINEAGEOSTV_ADB_TCP="@ADB_TCP@"
source build/envsetup.sh
lunch "@LUNCH@" >/dev/null 2>&1 || lunch "@FALLBACK@"
]=])
foreach(pair "AOSP=${AOSP}" "KERNEL_OUT=${KERNEL_OUT}" "NDK=${NDK}"
             "SDK=${SDK}" "SDK_BIN=${SDK_BIN}" "GRADLE=${GRADLE}" "DEPS=${DEPS}" "JAVA_HOME=${JAVA_HOME}"
             "TOOLS_PREFIX=${tools_prefix}"
             "WEBVIEW_APK=${WEBVIEW_APK}" "WEBVIEW_APK_REL=${WEBVIEW_APK_REL}"
             "ADB_TCP=${ADB_TCP}" "LUNCH=${LUNCH}" "FALLBACK=${FALLBACK}")
  string(FIND "${pair}" "=" eq)
  string(SUBSTRING "${pair}" 0 ${eq} key)
  math(EXPR value_start "${eq} + 1")
  string(SUBSTRING "${pair}" ${value_start} -1 value)
  string(REPLACE "@${key}@" "${value}" setup "${setup}")
endforeach()
set(graph_script "${setup}\nm nothing -j${JOBS}\n")
set(build_script "${setup}\nm bootimage systemimage vendorimage -j${JOBS}\n[ \"$(get_build_var TARGET_BUILD_VARIANT)\" = \"user\" ]\n[ \"$(get_build_var TARGET_CPU_VARIANT)\" = \"cortex-a76\" ]\n")

# Generate the build graph first so the flag check runs before compilation.
execute_process(
  COMMAND "${CMAKE_COMMAND}" -E env "PATH=${anchor_path}$ENV{PATH}"
          /bin/bash -c "${graph_script}"
  RESULT_VARIABLE rc)
if(NOT rc EQUAL 0)
  message(FATAL_ERROR "build_android.cmake: generating the Android build graph failed (${rc})")
endif()

# Soong must still select the Pi 5 target, not its A55 fallback.
set(variables "${AOSP}/out/soong/soong.lineage_rpi5_tv.variables")
if(NOT EXISTS "${variables}")
  message(FATAL_ERROR "build_android.cmake: ${variables} was not generated")
endif()
file(READ "${variables}" variables_text)
if(NOT variables_text MATCHES "\"DeviceCpuVariant\": \"cortex-a76\"")
  message(FATAL_ERROR "build_android.cmake: Soong does not select cortex-a76")
endif()

# Check the generated commands before compiling anything: last optimization,
# CPU and LTO flags win, and all device Rust flags are parsed the same way.
execute_process(
  COMMAND /bin/bash -c
    "set -o pipefail; '${NINJA}' -f out/combined-lineage_rpi5_tv.ninja -t commands systemimage vendorimage | /bin/sh '${checker}' android --label build_android --mcpu '${MCPU}'"
  WORKING_DIRECTORY "${AOSP}"
  OUTPUT_VARIABLE check_out ERROR_VARIABLE check_err RESULT_VARIABLE rc)
if(NOT rc EQUAL 0)
  message(FATAL_ERROR "build_android.cmake: compiler flag check failed\n${check_out}${check_err}")
endif()
string(STRIP "${check_out}" check_out)
message(STATUS "${check_out}")

execute_process(
  COMMAND "${CMAKE_COMMAND}" -E env "PATH=${anchor_path}$ENV{PATH}"
          /bin/bash -c "${build_script}"
  RESULT_VARIABLE rc)
if(NOT rc EQUAL 0)
  message(FATAL_ERROR "build_android.cmake: the Android build failed (${rc})")
endif()

foreach(image boot system vendor)
  if(NOT EXISTS "${OUT}/${image}.img")
    message(FATAL_ERROR "build_android.cmake: ${OUT}/${image}.img was not produced")
  endif()
endforeach()

file(WRITE "${STAMP}" "android built\n")
