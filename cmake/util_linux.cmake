# util-linux: sfdisk for the whole-card MBR image stage.  An explicit SFDISK-PATH
# or a host copy (HOST_BUILD=ON) is used in place; otherwise util-linux is
# fetched and built under deps/util-linux.
set(UTIL_LINUX_SOURCE_DIR "${LINEAGEOSTV_DEPS}/util-linux/source")
set(UTIL_LINUX_PREFIX "${LINEAGEOSTV_DEPS}/util-linux/install")
set(UTIL_LINUX_STAMP "${LINEAGEOSTV_WORK}/tools/util-linux.stamp")
set(_util_linux_needs_fetch OFF)
set(SFDISK_EXECUTABLE "${SFDISK-PATH}")
if(SFDISK_EXECUTABLE STREQUAL "" AND HOST_BUILD)
  find_program(LINEAGEOSTV_HOST_SFDISK sfdisk)
  if(LINEAGEOSTV_HOST_SFDISK)
    set(SFDISK_EXECUTABLE "${LINEAGEOSTV_HOST_SFDISK}")
  endif()
endif()
if(SFDISK_EXECUTABLE STREQUAL "")
  set(SFDISK_EXECUTABLE "${UTIL_LINUX_PREFIX}/bin/sfdisk")
  if(NOT EXISTS "${SFDISK_EXECUTABLE}")
    set(_util_linux_needs_fetch ON)
  endif()
elseif(NOT EXISTS "${SFDISK_EXECUTABLE}")
  message(FATAL_ERROR "util_linux.cmake: SFDISK-PATH does not exist: ${SFDISK_EXECUTABLE}")
endif()
set(SFDISK "${SFDISK_EXECUTABLE}")

if(_util_linux_needs_fetch)
  set(UTIL_LINUX_DIR "${UTIL_LINUX_SOURCE_DIR}")
  set(UTIL_LINUX_URL "https://www.kernel.org/pub/linux/utils/util-linux/v2.42/util-linux-2.42.tar.xz")
  set(UTIL_LINUX_GIT_URL "https://git.kernel.org/pub/scm/utils/util-linux/util-linux.git")
  set(UTIL_LINUX_REF "")
  set(UTIL_LINUX_SHA256 "3452b260bbaa775d6e749ac3bb22111785003fc1f444970025c8da26dfa758e9")
  if("${UTIL-LINUX-RELEASE}")
    set(UTIL_LINUX_RELEASE ON)
  else()
    set(UTIL_LINUX_RELEASE OFF)
  endif()
  lineageostv_fetch_source(UTIL_LINUX)
  add_custom_command(
    OUTPUT "${UTIL_LINUX_STAMP}"
    COMMAND "${CMAKE_COMMAND}"
            -DPACKAGE=util-linux -DSRC=${UTIL_LINUX_SOURCE_DIR}
            -DBUILD=${LINEAGEOSTV_WORK}/tools/util-linux
            -DPREFIX=${UTIL_LINUX_PREFIX} -DSTAMP=${UTIL_LINUX_STAMP}
            -DDEPS=${LINEAGEOSTV_DEPS}
            -P "${CMAKE_CURRENT_LIST_DIR}/build_tool.cmake"
    DEPENDS UTIL_LINUX_source "${CMAKE_CURRENT_LIST_DIR}/build_tool.cmake"
    COMMENT "Building util-linux sfdisk"
    VERBATIM
    USES_TERMINAL)
  add_custom_target(UTIL_LINUX_build DEPENDS "${UTIL_LINUX_STAMP}")
else()
  add_custom_target(UTIL_LINUX_build)
endif()
