# dosfstools: mkfs.fat and fsck.fat for the boot FAT stage.  Explicit
# MKFS-FAT-PATH/FSCK-FAT-PATH options or host copies (HOST_BUILD=ON) win;
# otherwise dosfstools is fetched and built under deps/dosfstools.
set(DOSFSTOOLS_SOURCE_DIR "${LINEAGEOSTV_DEPS}/dosfstools/source")
set(DOSFSTOOLS_PREFIX "${LINEAGEOSTV_DEPS}/dosfstools/install")
set(DOSFSTOOLS_STAMP "${LINEAGEOSTV_WORK}/tools/dosfstools.stamp")
set(_dosfstools_needs_fetch OFF)
foreach(spec IN ITEMS
        "MKFS_FAT|MKFS-FAT-PATH|mkfs.fat|sbin/mkfs.fat"
        "FSCK_FAT|FSCK-FAT-PATH|fsck.fat|sbin/fsck.fat")
  string(REPLACE "|" ";" parts "${spec}")
  list(GET parts 0 out)
  list(GET parts 1 option)
  list(GET parts 2 executable)
  list(GET parts 3 relative)
  set(value "${${option}}")
  if(value STREQUAL "" AND HOST_BUILD)
    find_program(LINEAGEOSTV_HOST_${out} ${executable})
    if(LINEAGEOSTV_HOST_${out})
      set(value "${LINEAGEOSTV_HOST_${out}}")
    endif()
  endif()
  if(value STREQUAL "")
    set(value "${DOSFSTOOLS_PREFIX}/${relative}")
    if(NOT EXISTS "${value}")
      set(_dosfstools_needs_fetch ON)
    endif()
  elseif(NOT EXISTS "${value}")
    message(FATAL_ERROR "dosfstools.cmake: ${option} does not exist: ${value}")
  endif()
  set(${out} "${value}")
endforeach()

if(_dosfstools_needs_fetch)
  set(DOSFSTOOLS_DIR "${DOSFSTOOLS_SOURCE_DIR}")
  set(DOSFSTOOLS_URL "https://github.com/dosfstools/dosfstools/releases/download/v4.2/dosfstools-4.2.tar.gz")
  set(DOSFSTOOLS_GIT_URL "https://github.com/dosfstools/dosfstools.git")
  set(DOSFSTOOLS_REF "")
  set(DOSFSTOOLS_SHA256 "64926eebf90092dca21b14259a5301b7b98e7b1943e8a201c7d726084809b527")
  if("${DOSFSTOOLS-RELEASE}")
    set(DOSFSTOOLS_RELEASE ON)
  else()
    set(DOSFSTOOLS_RELEASE OFF)
  endif()
  lineageostv_fetch_source(DOSFSTOOLS)
  add_custom_command(
    OUTPUT "${DOSFSTOOLS_STAMP}"
    COMMAND "${CMAKE_COMMAND}"
            -DPACKAGE=dosfstools -DSRC=${DOSFSTOOLS_SOURCE_DIR}
            -DBUILD=${LINEAGEOSTV_WORK}/tools/dosfstools
            -DPREFIX=${DOSFSTOOLS_PREFIX} -DSTAMP=${DOSFSTOOLS_STAMP}
            -DDEPS=${LINEAGEOSTV_DEPS}
            -P "${CMAKE_CURRENT_LIST_DIR}/build_tool.cmake"
    DEPENDS DOSFSTOOLS_source "${CMAKE_CURRENT_LIST_DIR}/build_tool.cmake"
    COMMENT "Building dosfstools"
    VERBATIM
    USES_TERMINAL)
  add_custom_target(DOSFSTOOLS_build DEPENDS "${DOSFSTOOLS_STAMP}")
else()
  add_custom_target(DOSFSTOOLS_build)
endif()
