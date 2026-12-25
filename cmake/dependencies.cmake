include_guard(GLOBAL)

# ---------------------------------------------------------------------------
# Build-tool location options.  An explicit -D<TOOL>-PATH always wins.  With
# HOST_BUILD=ON a missing option is detected on the host; otherwise the tool is
# fetched or built under LINEAGEOSTV_DEPS.  With HOST_BUILD=OFF host detection is
# skipped for every dependency and build tool; each one comes from or is fetched
# into LINEAGEOSTV_DEPS.  Only the bootstrap host environment (POSIX shell,
# cmake, git, curl, a C compiler, make and the AOSP host prerequisites) is not a
# fetched dependency.
# ---------------------------------------------------------------------------
set(LINEAGEOS-PATH "" CACHE PATH "Existing LineageOS checkout")
set(KERNEL-PATH "" CACHE PATH "Existing Raspberry Pi kernel checkout")
set(CHROMIUM-PATH "" CACHE PATH "Existing Chromium checkout")
set(DEPOT-TOOLS-PATH "" CACHE PATH "Existing depot_tools checkout")
set(REPO-PATH "" CACHE FILEPATH "Existing repo launcher")
set(MTOOLS-PATH "" CACHE PATH "Existing mtools install prefix")
set(LINUX-FIRMWARE-PATH "" CACHE PATH "Existing linux-firmware checkout")
set(ANDROID-NDK-PATH "" CACHE PATH "Existing Android NDK")
set(ANDROID-SDK-PATH "" CACHE PATH "Existing Android SDK or command-line tools")
set(GRADLE-PATH "" CACHE PATH "Existing Gradle distribution")

set(NINJA-PATH "" CACHE FILEPATH "ninja executable")
set(JAVA-PATH "" CACHE FILEPATH "java executable or JDK home")
set(SFDISK-PATH "" CACHE FILEPATH "sfdisk executable")
set(MKE2FS-PATH "" CACHE FILEPATH "mke2fs executable")
set(MKFS-FAT-PATH "" CACHE FILEPATH "mkfs.fat executable")
set(FSCK-FAT-PATH "" CACHE FILEPATH "fsck.fat executable")
set(E2FSCK-PATH "" CACHE FILEPATH "e2fsck executable")
set(RESIZE2FS-PATH "" CACHE FILEPATH "resize2fs executable")
set(DEBUGFS-PATH "" CACHE FILEPATH "debugfs executable")
set(TRUNCATE-PATH "" CACHE FILEPATH "truncate executable")
set(CP-PATH "" CACHE FILEPATH "cp executable")
set(DD-PATH "" CACHE FILEPATH "dd executable")
set(DTC-PATH "" CACHE FILEPATH "dtc executable")
set(FDTGET-PATH "" CACHE FILEPATH "fdtget executable")
set(FDTOVERLAY-PATH "" CACHE FILEPATH "fdtoverlay executable")

# A RELEASE option downloads the latest release archive; OFF clones the
# master/main source repository when one is available.
option(ANDROID-NDK-RELEASE "Download the Android NDK release archive (OFF: clone its source)" ON)
option(ANDROID-SDK-RELEASE "Download the Android SDK command-line tools release (OFF: clone their source)" ON)
option(GRADLE-RELEASE "Download the Gradle release archive (OFF: clone its source)" ON)
option(REPO-RELEASE "Download the repo release launcher (OFF: clone git-repo)" ON)
option(MTOOLS-RELEASE "Download the mtools release tarball (OFF: clone its source)" ON)
option(LINUX-FIRMWARE-RELEASE "Download the linux-firmware release snapshot (OFF: clone its source)" ON)
option(DEPOT-TOOLS-RELEASE "Download the depot_tools source archive (OFF: clone its source)" ON)
option(NINJA-RELEASE "Download the Ninja release binary (OFF: clone and build its source)" ON)
option(JAVA-RELEASE "Download the Temurin JDK 21 release archive (OFF: clone OpenJDK source)" ON)
option(COREUTILS-RELEASE "Download the GNU coreutils release archive (OFF: clone its source)" ON)
option(UTIL-LINUX-RELEASE "Download the util-linux release archive (OFF: clone its source)" ON)
option(E2FSPROGS-RELEASE "Download the e2fsprogs release archive (OFF: clone its source)" ON)
option(DOSFSTOOLS-RELEASE "Download the dosfstools release archive (OFF: clone its source)" ON)
option(DTC-RELEASE "Download the device-tree-compiler release archive (OFF: clone its source)" ON)

# Source synchronisation options for checkouts managed with repo or gclient.
option(LINEAGEOS_GIT "Sync the latest LineageOS branch (OFF: use the pinned checkout)" ON)
option(KERNEL_GIT "Sync the latest Raspberry Pi kernel branch (OFF: use the pinned checkout)" ON)
option(CHROMIUM_GIT "Sync the latest Chromium source (OFF: use the existing checkout)" ON)
option(MESA_GIT "Sync external/mesa3d-rpi to the latest branch" ON)
option(DEPOT_TOOLS_GIT "Update a deps-owned depot_tools checkout" ON)

# Legacy overrides accepted so existing build invocations do not break.
if("${REPO-PATH}" STREQUAL "" AND DEFINED LINEAGEOSTV_REPO AND NOT "${LINEAGEOSTV_REPO}" STREQUAL "")
  set(REPO-PATH "${LINEAGEOSTV_REPO}")
endif()
if("${MTOOLS-PATH}" STREQUAL "" AND DEFINED LINEAGEOSTV_MTOOLS AND NOT "${LINEAGEOSTV_MTOOLS}" STREQUAL "")
  set(MTOOLS-PATH "${LINEAGEOSTV_MTOOLS}")
endif()
if("${NINJA-PATH}" STREQUAL "" AND DEFINED LINEAGEOSTV_NINJA AND NOT "${LINEAGEOSTV_NINJA}" STREQUAL "")
  set(NINJA-PATH "${LINEAGEOSTV_NINJA}")
endif()
if("${JAVA-PATH}" STREQUAL "" AND DEFINED LINEAGEOSTV_JAVA_HOME AND NOT "${LINEAGEOSTV_JAVA_HOME}" STREQUAL "")
  if(EXISTS "${LINEAGEOSTV_JAVA_HOME}/bin/java")
    set(JAVA-PATH "${LINEAGEOSTV_JAVA_HOME}/bin/java")
  endif()
endif()
foreach(pair
        "SFDISK-PATH|LINEAGEOSTV_SFDISK"
        "MKE2FS-PATH|LINEAGEOSTV_MKE2FS"
        "MKFS-FAT-PATH|LINEAGEOSTV_MKFS_FAT"
        "FSCK-FAT-PATH|LINEAGEOSTV_FSCK_FAT"
        "E2FSCK-PATH|LINEAGEOSTV_E2FSCK"
        "RESIZE2FS-PATH|LINEAGEOSTV_RESIZE2FS"
        "DEBUGFS-PATH|LINEAGEOSTV_DEBUGFS"
        "TRUNCATE-PATH|LINEAGEOSTV_TRUNCATE"
        "CP-PATH|LINEAGEOSTV_CP"
        "DD-PATH|LINEAGEOSTV_DD")
  string(REPLACE "|" ";" parts "${pair}")
  list(GET parts 0 new_name)
  list(GET parts 1 old_name)
  if("${${new_name}}" STREQUAL "" AND DEFINED ${old_name} AND NOT "${${old_name}}" STREQUAL "")
    set(${new_name} "${${old_name}}")
  endif()
endforeach()

if("${LINEAGEOS-PATH}" STREQUAL "")
  set(LINEAGEOS_DIR "${LINEAGEOSTV_DEPS}/lineageos")
else()
  set(LINEAGEOS_DIR "${LINEAGEOS-PATH}")
endif()
if("${KERNEL-PATH}" STREQUAL "")
  set(KERNEL_DIR "${LINEAGEOSTV_DEPS}/kernel")
else()
  set(KERNEL_DIR "${KERNEL-PATH}")
endif()
if("${CHROMIUM-PATH}" STREQUAL "")
  set(CHROMIUM_DIR "${LINEAGEOSTV_DEPS}/chromium")
else()
  set(CHROMIUM_DIR "${CHROMIUM-PATH}")
endif()
set(LINEAGEOSTV_MCPU "cortex-a76+crc+crypto" CACHE STRING
    "Pi 5 -mcpu target for Android, kernel and Chromium builds")


# ---------------------------------------------------------------------------
# Verify a vendored prebuilt payload against its pinned SHA-256.  The
# prebuilt APKs, GApps zips and Widevine zip live in vendor/ and are never
# downloaded at build time.
# ---------------------------------------------------------------------------
function(lineageostv_vendor_file FILE EXPECTED_SHA256 LABEL)
  if(NOT EXISTS "${FILE}")
    message(FATAL_ERROR "dependencies.cmake: vendored ${LABEL} is missing at ${FILE}")
  endif()
  file(SHA256 "${FILE}" actual)
  if(NOT actual STREQUAL EXPECTED_SHA256)
    message(FATAL_ERROR
            "dependencies.cmake: vendored ${LABEL} at ${FILE} does not match its pinned SHA-256 (got ${actual})")
  endif()
endfunction()

# ---------------------------------------------------------------------------
# Fetch one dependency at build time.  <NAME>_DIR, <NAME>_URL,
# <NAME>_GIT_URL and <NAME>_RELEASE must be set by the module that owns it.
# RELEASE=ON downloads and extracts the release archive; OFF clones the git
# source.  The directory is the output, so an existing tree is used as is.
# ---------------------------------------------------------------------------
function(lineageostv_fetch_source NAME)
  if(EXISTS "${${NAME}_DIR}/.")
    add_custom_target(${NAME}_source)
    return()
  endif()
  if(NOT DEFINED ${NAME}_URL OR NOT DEFINED ${NAME}_GIT_URL
     OR NOT DEFINED ${NAME}_RELEASE)
    message(FATAL_ERROR
            "lineageostv_fetch_source: ${NAME}_URL, ${NAME}_GIT_URL and ${NAME}_RELEASE are required")
  endif()
  if(NOT DEFINED ${NAME}_SHA256)
    set(${NAME}_SHA256 "")
  endif()
  add_custom_command(
    OUTPUT "${${NAME}_DIR}"
    COMMAND "${CMAKE_COMMAND}"
            -DNAME=${NAME} -DDIR=${${NAME}_DIR} -DURL=${${NAME}_URL}
            -DGIT_URL=${${NAME}_GIT_URL} -DRELEASE=${${NAME}_RELEASE}
            -DSHA256=${${NAME}_SHA256}
            -DREF=${${NAME}_REF} -DCOMMIT=${${NAME}_COMMIT}
            -DSUBMODULES=${${NAME}_SUBMODULES}
            -P "${CMAKE_CURRENT_LIST_DIR}/fetch_dep.cmake"
    DEPENDS "${CMAKE_CURRENT_LIST_DIR}/fetch_dep.cmake"
    COMMENT "Fetching ${NAME} into ${${NAME}_DIR}"
    VERBATIM
    USES_TERMINAL)
  add_custom_target(${NAME}_source DEPENDS "${${NAME}_DIR}")
endfunction()

# A dependency tree that is managed by repo/gclient rather than a plain clone.
# The option controls whether its sync command runs; the tree itself is never
# fetched here.
function(lineageostv_dep_target NAME)
  add_custom_target(${NAME}_source)
endfunction()
