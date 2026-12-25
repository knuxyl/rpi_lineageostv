cmake_minimum_required(VERSION 3.21)

project(lineageostv_rpi5 LANGUAGES NONE)

list(APPEND CMAKE_MODULE_PATH "${CMAKE_CURRENT_SOURCE_DIR}/cmake")

# --------------------------------------------------------------------------
# Options.  Every variant is on by default.  WebView is always built from
# Chromium source.
# --------------------------------------------------------------------------
option(LINEAGEOSTV_VARIANT_STOCK "Build the stock image" ON)
option(LINEAGEOSTV_VARIANT_GAPPS_MINIMAL "Build the MindTheGapps minimal image" ON)
option(LINEAGEOSTV_VARIANT_GAPPS_FULL "Build the MindTheGapps full image" ON)
option(LINEAGEOSTV_VARIANT_GTV "Build the Google TV image" ON)
option(LINEAGEOSTV_BUILD_IMAGE "Assemble the whole-card images in build/images" ON)
option(LINEAGEOSTV_ADB_TCP "Expose adb over TCP at boot" OFF)
option(LINEAGEOSTV_SYNC_SOURCES
       "Sync an existing LineageOS checkout with repo sync (off fetches it only when missing)" OFF)
option(HOST_BUILD
       "Use build tools found on the host before fetching them into deps/" ON)

set(LINEAGEOS_VERSION "24.0" CACHE STRING "LineageOS version in the image names")
set(LINEAGEOS_BRANCH "lineage-24.0" CACHE STRING "LineageOS manifest branch")
set(LINEAGEOS_MANIFEST_URL "https://github.com/LineageOS/android.git" CACHE STRING
    "LineageOS manifest repository")
set(LINEAGEOS_PRODUCT "lineage_rpi5_tv" CACHE STRING "Product to lunch")
set(LINEAGEOS_RELEASE "cp2a" CACHE STRING "LineageOS release configuration")
set(LINEAGEOS_VARIANT "user" CACHE STRING "Build variant")
set(LINEAGEOS_LUNCH "${LINEAGEOS_PRODUCT}-${LINEAGEOS_RELEASE}-${LINEAGEOS_VARIANT}"
    CACHE STRING "Full lunch target")
set(LINEAGEOS_JOBS "" CACHE STRING "Parallel jobs (empty: logical cores)")

if(LINEAGEOS_JOBS STREQUAL "")
  cmake_host_system_information(RESULT LINEAGEOS_JOBS QUERY NUMBER_OF_LOGICAL_CORES)
endif()
set(LINEAGEOSTV_ANDROID_JOBS "8" CACHE STRING
    "Parallel jobs for the Android stage (8 avoids link OOM; empty: logical cores)")
if(LINEAGEOSTV_ANDROID_JOBS STREQUAL "")
  set(LINEAGEOSTV_ANDROID_JOBS "${LINEAGEOS_JOBS}")
endif()

set(LINEAGEOSTV_DEPS "${CMAKE_CURRENT_SOURCE_DIR}/deps" CACHE PATH
    "Dependency checkout and download cache")
set(LINEAGEOSTV_VENDOR "${CMAKE_CURRENT_SOURCE_DIR}/vendor" CACHE PATH
    "Vendored prebuilt APKs, GApps zips and Widevine zip")
set(LINEAGEOSTV_BUILD "${CMAKE_CURRENT_SOURCE_DIR}/build" CACHE PATH
    "Build products")
set(LINEAGEOSTV_PARTITIONS "${LINEAGEOSTV_BUILD}/partitions")
set(LINEAGEOSTV_IMAGES "${LINEAGEOSTV_BUILD}/images")
set(LINEAGEOSTV_WORK "${LINEAGEOSTV_BUILD}/work")
set(LINEAGEOSTV_STAMPS "${CMAKE_CURRENT_BINARY_DIR}/stamps")

file(MAKE_DIRECTORY "${LINEAGEOSTV_PARTITIONS}" "${LINEAGEOSTV_IMAGES}"
     "${LINEAGEOSTV_WORK}" "${LINEAGEOSTV_WORK}/tools" "${LINEAGEOSTV_STAMPS}")

# --------------------------------------------------------------------------
# Dependency modules.  Each file owns one dependency and its cmake/ script.
# --------------------------------------------------------------------------
include(dependencies)
include(coreutils)
include(util_linux)
include(e2fsprogs)
include(dosfstools)
include(dtc)
include(ninja)
include(java)
include(android_sdk)
include(android_ndk)
include(gradle)
include(depot_tools)
include(linux_firmware)
include(repo)
include(mtools)
include(kernel)
include(chromium)
include(widevine)
include(lineageos)
include(apps)
include(source_apps)
include(gapps)

# --------------------------------------------------------------------------
# Products.  variants.cmake packs the partition images; image.cmake assembles
# one whole-card image per enabled variant.  The default target is image.
# --------------------------------------------------------------------------
include(variants)
include(image)

add_custom_target(sources DEPENDS "${LINEAGEOS_SYNC_STAMP}")
add_custom_target(patched DEPENDS "${LINEAGEOS_PATCH_STAMP}")
add_custom_target(webview DEPENDS "${WEBVIEW_APK}")
if(LINEAGEOSTV_BUILD_IMAGE)
  add_custom_target(image ALL DEPENDS ${LINEAGEOSTV_WHOLE_IMAGES})
else()
  add_custom_target(android ALL DEPENDS "${LINEAGEOS_BUILD_STAMP}")
endif()
