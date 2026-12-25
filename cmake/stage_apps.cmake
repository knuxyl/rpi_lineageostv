# Build TvRecents with the AOSP host tools, sign it with the platform key and
# stage it beside a manifest of the files the image packer must include.
foreach(var AOSP OUT APP WORK STAMP JAVAC JAR)
  if(NOT DEFINED ${var})
    message(FATAL_ERROR "stage_apps.cmake: ${var} is required")
  endif()
endforeach()

function(run)
  execute_process(COMMAND ${ARGN} RESULT_VARIABLE rc)
  if(NOT rc EQUAL 0)
    message(FATAL_ERROR "stage_apps.cmake: ${ARGN} failed (${rc})")
  endif()
endfunction()

set(aapt2 "${AOSP}/out/host/linux-x86/bin/aapt2")
set(d8 "${AOSP}/out/host/linux-x86/bin/d8")
set(zipalign "${AOSP}/out/host/linux-x86/bin/zipalign")
set(apksigner "${AOSP}/out/host/linux-x86/bin/apksigner")
set(androidjar "${AOSP}/prebuilts/sdk/current/public/android.jar")
set(security "${AOSP}/build/make/target/product/security")
foreach(tool ${aapt2} ${d8} ${zipalign} ${apksigner} ${androidjar} ${JAVAC} ${JAR})
  if(NOT EXISTS "${tool}")
    message(FATAL_ERROR "stage_apps.cmake: ${tool} is missing")
  endif()
endforeach()

file(REMOVE_RECURSE "${WORK}")
file(MAKE_DIRECTORY "${WORK}/gen" "${WORK}/classes" "${WORK}/dex")
run("${aapt2}" compile --dir "${APP}/res" -o "${WORK}/res.zip")
run("${aapt2}" link -o "${WORK}/TvRecents-unsigned.apk" -I "${androidjar}"
    --manifest "${APP}/AndroidManifest.xml" --java "${WORK}/gen"
    --min-sdk-version 36 --target-sdk-version 37 "${WORK}/res.zip")

file(GLOB_RECURSE sources "${APP}/src/*.java" "${WORK}/gen/*.java")
if(NOT sources)
  message(FATAL_ERROR "stage_apps.cmake: no Java sources")
endif()
run("${JAVAC}" --release 17 -classpath "${androidjar}" -d "${WORK}/classes" ${sources})
execute_process(COMMAND "${JAR}" cf "${WORK}/classes.jar" -C "${WORK}/classes" .
                RESULT_VARIABLE rc)
if(NOT rc EQUAL 0)
  message(FATAL_ERROR "stage_apps.cmake: jar failed")
endif()
run("${d8}" --min-api 36 --lib "${androidjar}" --output "${WORK}/dex"
    "${WORK}/classes.jar")
execute_process(COMMAND "${JAR}" --update --file "${WORK}/TvRecents-unsigned.apk"
                        -C "${WORK}/dex" classes.dex
                RESULT_VARIABLE rc)
if(NOT rc EQUAL 0)
  message(FATAL_ERROR "stage_apps.cmake: cannot add classes.dex")
endif()
run("${zipalign}" -f -p 4 "${WORK}/TvRecents-unsigned.apk"
    "${WORK}/TvRecents-aligned.apk")
run("${apksigner}" sign --key "${security}/platform.pk8"
    --cert "${security}/platform.x509.pem" --min-sdk-version 36
    --out "${WORK}/TvRecents.apk" "${WORK}/TvRecents-aligned.apk")
run("${apksigner}" verify "${WORK}/TvRecents.apk")

# Android loads classes.dex from the APK root.  A dex nested under another
# directory installs normally but the activity crashes with ClassNotFoundException.
execute_process(COMMAND "${JAR}" tf "${WORK}/TvRecents.apk"
                OUTPUT_VARIABLE apk_entries RESULT_VARIABLE rc)
if(NOT rc EQUAL 0)
  message(FATAL_ERROR "stage_apps.cmake: cannot list TvRecents.apk")
endif()
string(REPLACE "\n" ";" apk_entry_list "${apk_entries}")
list(FIND apk_entry_list "classes.dex" dex_index)
if(dex_index EQUAL -1)
  message(FATAL_ERROR "stage_apps.cmake: TvRecents.apk has no root classes.dex")
endif()

execute_process(COMMAND "${aapt2}" dump badging "${WORK}/TvRecents.apk"
                OUTPUT_VARIABLE badging RESULT_VARIABLE rc)
if(NOT rc EQUAL 0 OR NOT badging MATCHES "package: name='com.android.tv.recents'")
  message(FATAL_ERROR "stage_apps.cmake: the package name is wrong")
endif()

# The cards read other apps' labels, banners and icons.  The package manager hides
# those from an app that does not hold QUERY_ALL_PACKAGES, and every card would
# then show the package name over an empty background.
execute_process(COMMAND "${aapt2}" dump permissions "${WORK}/TvRecents.apk"
                OUTPUT_VARIABLE permissions RESULT_VARIABLE rc)
if(NOT rc EQUAL 0
   OR NOT permissions MATCHES "android.permission.QUERY_ALL_PACKAGES")
  message(FATAL_ERROR "stage_apps.cmake: TvRecents does not request QUERY_ALL_PACKAGES")
endif()

file(MAKE_DIRECTORY "${OUT}/system/priv-app/TvRecents" "${OUT}/system/etc/permissions")
file(COPY_FILE "${WORK}/TvRecents.apk"
     "${OUT}/system/priv-app/TvRecents/TvRecents.apk" ONLY_IF_DIFFERENT)
file(COPY_FILE "${APP}/privapp-permissions-tvrecents.xml"
     "${OUT}/system/etc/permissions/privapp-permissions-tvrecents.xml" ONLY_IF_DIFFERENT)
file(WRITE "${OUT}/system-staged.files"
  "priv-app/TvRecents/TvRecents.apk\netc/permissions/privapp-permissions-tvrecents.xml\n")
file(WRITE "${STAMP}" "apps staged\n")
