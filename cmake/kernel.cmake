# Raspberry Vanilla kernel for the Pi 5.  The Android boot image consumes only
# the staged Image, DTBs, overlays and modules.  KERNEL_GIT and the source sync
# keep the checkout on the latest android-17.0 branch.
set(KERNEL_SRC "${KERNEL_DIR}")
set(KERNEL_STAGE "${LINEAGEOSTV_BUILD}/kernel")
set(KERNEL_SYNC_STAMP "${LINEAGEOSTV_STAMPS}/kernel-sources")
set(KERNEL_BUILD_STAMP "${LINEAGEOSTV_STAMPS}/kernel-built")
set(LINEAGEOSTV_KERNEL_TOOL_DIRS "")
foreach(tool DTC_EXECUTABLE FDTGET_EXECUTABLE FDTOVERLAY_EXECUTABLE)
  if(NOT "${${tool}}" STREQUAL "")
    get_filename_component(tool_dir "${${tool}}" DIRECTORY)
    list(APPEND LINEAGEOSTV_KERNEL_TOOL_DIRS "${tool_dir}")
  endif()
endforeach()
if(NOT LINEAGEOSTV_JAVA_HOME STREQUAL "")
  list(APPEND LINEAGEOSTV_KERNEL_TOOL_DIRS "${LINEAGEOSTV_JAVA_HOME}/bin")
endif()
list(REMOVE_DUPLICATES LINEAGEOSTV_KERNEL_TOOL_DIRS)
string(REPLACE ";" ":" LINEAGEOSTV_KERNEL_TOOLS_PATH "${LINEAGEOSTV_KERNEL_TOOL_DIRS}")

file(GLOB KERNEL_PATCHES CONFIGURE_DEPENDS
     "${CMAKE_CURRENT_SOURCE_DIR}/patches/kernel-brcm-rpi/*.patch")

if(NOT EXISTS "${KERNEL_SRC}/common")
  add_custom_command(
    OUTPUT "${KERNEL_SYNC_STAMP}"
    COMMAND "${CMAKE_COMMAND}" -E make_directory "${KERNEL_SRC}" "${LINEAGEOSTV_DEPS}/home"
    COMMAND "${CMAKE_COMMAND}" -E env "HOME=${LINEAGEOSTV_DEPS}/home"
            git config --global user.name "LineageOS TV build"
    COMMAND "${CMAKE_COMMAND}" -E env "HOME=${LINEAGEOSTV_DEPS}/home"
            git config --global user.email "build@invalid"
    COMMAND "${CMAKE_COMMAND}" -E env "HOME=${LINEAGEOSTV_DEPS}/home"
            git config --global color.ui never
    COMMAND "${CMAKE_COMMAND}" -E env "HOME=${LINEAGEOSTV_DEPS}/home"
            "${CMAKE_COMMAND}" -E chdir "${KERNEL_SRC}"
            "${REPO_BIN}" init -u https://android.googlesource.com/kernel/manifest
            -b common-android17-6.18-lts --depth=1 --no-clone-bundle
    COMMAND "${CMAKE_COMMAND}" -E make_directory "${KERNEL_SRC}/.repo/local_manifests"
    COMMAND "${CMAKE_COMMAND}" -E copy
            "${CMAKE_CURRENT_SOURCE_DIR}/src/manifest/kernel-brcm-rpi.xml"
            "${KERNEL_SRC}/.repo/local_manifests/manifest_brcm_rpi.xml"
    COMMAND "${CMAKE_COMMAND}" -E env "HOME=${LINEAGEOSTV_DEPS}/home"
            "${CMAKE_COMMAND}" -E chdir "${KERNEL_SRC}"
            "${REPO_BIN}" sync -c -j${LINEAGEOS_JOBS} --force-sync
            --no-clone-bundle --no-tags --retry-fetches=5
    COMMAND "${CMAKE_COMMAND}" -E touch "${KERNEL_SYNC_STAMP}"
    DEPENDS "${REPO_BIN}" "${CMAKE_CURRENT_SOURCE_DIR}/src/manifest/kernel-brcm-rpi.xml"
    COMMENT "Fetching the Raspberry Pi 5 kernel"
    VERBATIM
    USES_TERMINAL)
elseif(LINEAGEOSTV_SYNC_SOURCES AND KERNEL_GIT)
  add_custom_command(
    OUTPUT "${KERNEL_SYNC_STAMP}"
    COMMAND "${CMAKE_COMMAND}" -E make_directory "${KERNEL_SRC}/.repo/local_manifests"
    COMMAND "${CMAKE_COMMAND}" -E copy
            "${CMAKE_CURRENT_SOURCE_DIR}/src/manifest/kernel-brcm-rpi.xml"
            "${KERNEL_SRC}/.repo/local_manifests/manifest_brcm_rpi.xml"
    COMMAND "${CMAKE_COMMAND}" -E env "HOME=${LINEAGEOSTV_DEPS}/home"
            "${REPO_BIN}" sync -c -j${LINEAGEOS_JOBS} --force-sync
            --no-clone-bundle --no-tags --retry-fetches=5
    COMMAND "${CMAKE_COMMAND}" -E touch "${KERNEL_SYNC_STAMP}"
    WORKING_DIRECTORY "${KERNEL_SRC}"
    DEPENDS "${REPO_BIN}" "${CMAKE_CURRENT_SOURCE_DIR}/src/manifest/kernel-brcm-rpi.xml"
    COMMENT "Syncing the Raspberry Pi 5 kernel to the latest branch"
    VERBATIM
    USES_TERMINAL)
else()
  add_custom_command(OUTPUT "${KERNEL_SYNC_STAMP}"
                     COMMAND "${CMAKE_COMMAND}" -E touch "${KERNEL_SYNC_STAMP}"
                     VERBATIM)
endif()

add_custom_command(
  OUTPUT "${KERNEL_BUILD_STAMP}" "${KERNEL_STAGE}/Image"
  COMMAND "${CMAKE_COMMAND}"
          -DSRC=${KERNEL_SRC} -DSTAGE=${KERNEL_STAGE} -DSTAMP=${KERNEL_BUILD_STAMP}
          -DJOBS=${LINEAGEOS_JOBS} -DMCPU=${LINEAGEOSTV_MCPU}
          -DDEPS=${LINEAGEOSTV_DEPS} -DFDTGET=${FDTGET_EXECUTABLE}
          -DDTC=${DTC_EXECUTABLE} -DFDTOVERLAY=${FDTOVERLAY_EXECUTABLE}
          -DJAVA_HOME=${LINEAGEOSTV_JAVA_HOME}
          -DTOOLS_PATH=${LINEAGEOSTV_KERNEL_TOOLS_PATH}
          -P "${CMAKE_CURRENT_LIST_DIR}/build_kernel.cmake"
  DEPENDS "${KERNEL_SYNC_STAMP}" ${KERNEL_PATCHES} DTC_build
          "${CMAKE_CURRENT_LIST_DIR}/build_kernel.cmake"
  COMMENT "Building and staging the source kernel"
  VERBATIM
  USES_TERMINAL)

add_custom_target(kernel DEPENDS "${KERNEL_BUILD_STAMP}")
