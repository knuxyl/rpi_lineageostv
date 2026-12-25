# The LineageOS tree: sources, patches and the partition images.  AOSP's own
# envsetup/lunch/m drives the Android build; everything around it is CMake.
set(LINEAGEOS_SRC "${LINEAGEOS_DIR}")
set(LINEAGEOS_OUT "${LINEAGEOS_SRC}/out/target/product/rpi5")
set(LINEAGEOS_SYNC_STAMP "${LINEAGEOSTV_STAMPS}/sources")
set(LINEAGEOS_PATCH_STAMP "${LINEAGEOSTV_STAMPS}/patched")
set(LINEAGEOS_BUILD_STAMP "${LINEAGEOSTV_STAMPS}/android")

file(GLOB_RECURSE LINEAGEOSTV_PATCHES CONFIGURE_DEPENDS
     "${CMAKE_CURRENT_SOURCE_DIR}/patches/*/*.patch")
list(SORT LINEAGEOSTV_PATCHES)
list(FILTER LINEAGEOSTV_PATCHES EXCLUDE REGEX "/patches/(kernel-brcm-rpi|chromium)/")

add_custom_command(
  OUTPUT "${LINEAGEOS_SYNC_STAMP}"
  COMMAND "${CMAKE_COMMAND}" -E make_directory "${LINEAGEOSTV_STAMPS}"
  COMMAND "${CMAKE_COMMAND}"
          -DREPO=${REPO_BIN} -DDEPS=${LINEAGEOSTV_DEPS} -DAOSP=${LINEAGEOS_SRC}
          -DBRANCH=${LINEAGEOS_BRANCH}
          -DMANIFEST_URL=${LINEAGEOS_MANIFEST_URL}
          -DLOCAL_MANIFEST=${CMAKE_CURRENT_SOURCE_DIR}/src/manifest/lineageostv.xml
          -DJOBS=${LINEAGEOS_JOBS} -DSTAMP=${LINEAGEOS_SYNC_STAMP}
          -DSYNC=${LINEAGEOSTV_SYNC_SOURCES}
          -DLINEAGEOS_GIT=${LINEAGEOS_GIT} -DMESA_GIT=${MESA_GIT}
          -DPATCH_STAMP=${LINEAGEOS_PATCH_STAMP}
          -P "${CMAKE_CURRENT_LIST_DIR}/sync_sources.cmake"
  DEPENDS "${REPO_BIN}" "${CMAKE_CURRENT_SOURCE_DIR}/src/manifest/lineageostv.xml"
          "${CMAKE_CURRENT_LIST_DIR}/sync_sources.cmake"
  COMMENT "Fetching LineageOS ${LINEAGEOS_BRANCH}"
  VERBATIM
  USES_TERMINAL)

add_custom_command(
  OUTPUT "${LINEAGEOS_PATCH_STAMP}"
  COMMAND "${CMAKE_COMMAND}"
          -DAOSP=${LINEAGEOS_SRC} -DPATCHES=${CMAKE_CURRENT_SOURCE_DIR}/patches
          -DSTAMP=${LINEAGEOS_PATCH_STAMP}
          -P "${CMAKE_CURRENT_LIST_DIR}/apply_patches.cmake"
  DEPENDS "${LINEAGEOS_SYNC_STAMP}" ${LINEAGEOSTV_PATCHES}
          "${CMAKE_CURRENT_LIST_DIR}/apply_patches.cmake"
  COMMENT "Applying the device-tree patches"
  VERBATIM
  USES_TERMINAL)

# Android's custom boot-image rule calls host build tools such as mkfs.fat,
# mmd and mcopy.  Put every resolved tool directory first on PATH so a fetched
# HOST_BUILD=OFF tool is used instead of a host copy.
set(LINEAGEOSTV_ANDROID_TOOLS_PATH "")
foreach(tool CP DD TRUNCATE MKFS_FAT FSCK_FAT MKE2FS E2FSCK RESIZE2FS DEBUGFS
             SFDISK_EXECUTABLE DTC_EXECUTABLE FDTGET_EXECUTABLE FDTOVERLAY_EXECUTABLE)
  if(DEFINED ${tool} AND NOT "${${tool}}" STREQUAL "")
    get_filename_component(tool_dir "${${tool}}" DIRECTORY)
    list(APPEND LINEAGEOSTV_ANDROID_TOOLS_PATH "${tool_dir}")
  endif()
endforeach()
if(NOT LINEAGEOSTV_JAVA_HOME STREQUAL "")
  list(APPEND LINEAGEOSTV_ANDROID_TOOLS_PATH "${LINEAGEOSTV_JAVA_HOME}/bin")
endif()
list(REMOVE_DUPLICATES LINEAGEOSTV_ANDROID_TOOLS_PATH)
string(REPLACE ";" ":" LINEAGEOSTV_ANDROID_TOOLS_PATH "${LINEAGEOSTV_ANDROID_TOOLS_PATH}")

add_custom_command(
  OUTPUT "${LINEAGEOS_BUILD_STAMP}"
  BYPRODUCTS "${LINEAGEOS_OUT}/boot.img" "${LINEAGEOS_OUT}/system.img"
             "${LINEAGEOS_OUT}/vendor.img"
  COMMAND "${CMAKE_COMMAND}"
          -DAOSP=${LINEAGEOS_SRC} -DOUT=${LINEAGEOS_OUT} -DLUNCH=${LINEAGEOS_LUNCH}
          -DFALLBACK=${LINEAGEOS_PRODUCT}-user -DJOBS=${LINEAGEOSTV_ANDROID_JOBS}
          -DMTOOLS=${MTOOLS_BIN} -DKERNEL_OUT=${KERNEL_STAGE}
          -DWEBVIEW_APK=${WEBVIEW_APK} -DADB_TCP=${LINEAGEOSTV_ADB_TCP}
          -DNDK=${ANDROID_NDK_DIR} -DSDK=${ANDROID_SDK_DIR}
          -DSDK_BIN=${ANDROID_SDK_BIN_DIR} -DNINJA=${NINJA_EXECUTABLE}
          -DGRADLE=${GRADLE_DIR} -DDEPS=${LINEAGEOSTV_DEPS}
          -DTOOLS_PATH=${LINEAGEOSTV_ANDROID_TOOLS_PATH}
          -DJAVA_HOME=${LINEAGEOSTV_JAVA_HOME}
          -DMCPU=${LINEAGEOSTV_MCPU} -DSTAMP=${LINEAGEOS_BUILD_STAMP}
          -P "${CMAKE_CURRENT_LIST_DIR}/build_android.cmake"
  DEPENDS "${LINEAGEOS_PATCH_STAMP}" "${KERNEL_BUILD_STAMP}" "${WEBVIEW_APK}"
          ANDROID_NDK_source ANDROID_SDK_source GRADLE_source
          NINJA_source JAVA_source COREUTILS_build DOSFSTOOLS_build
          lineageostv_mtools
          "${CMAKE_CURRENT_LIST_DIR}/build_android.cmake"
  COMMENT "Building bootimage systemimage vendorimage"
  VERBATIM
  USES_TERMINAL)
