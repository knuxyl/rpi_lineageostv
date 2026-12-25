# e2fsprogs: mke2fs, e2fsck, resize2fs and debugfs.  Explicit MKE2FS-PATH,
# E2FSCK-PATH, RESIZE2FS-PATH and DEBUGFS-PATH options or host copies
# (HOST_BUILD=ON) win; otherwise e2fsprogs is fetched and built under deps/.
set(E2FSPROGS_SOURCE_DIR "${LINEAGEOSTV_DEPS}/e2fsprogs/source")
set(E2FSPROGS_PREFIX "${LINEAGEOSTV_DEPS}/e2fsprogs/install")
set(E2FSPROGS_STAMP "${LINEAGEOSTV_WORK}/tools/e2fsprogs.stamp")
set(_e2fsprogs_needs_fetch OFF)
foreach(spec IN ITEMS
        "MKE2FS|MKE2FS-PATH|mke2fs|sbin/mke2fs"
        "E2FSCK|E2FSCK-PATH|e2fsck|sbin/e2fsck"
        "RESIZE2FS|RESIZE2FS-PATH|resize2fs|sbin/resize2fs"
        "DEBUGFS|DEBUGFS-PATH|debugfs|sbin/debugfs")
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
    set(value "${E2FSPROGS_PREFIX}/${relative}")
    if(NOT EXISTS "${value}")
      set(_e2fsprogs_needs_fetch ON)
    endif()
  elseif(NOT EXISTS "${value}")
    message(FATAL_ERROR "e2fsprogs.cmake: ${option} does not exist: ${value}")
  endif()
  set(${out} "${value}")
endforeach()

if(_e2fsprogs_needs_fetch)
  set(E2FSPROGS_DIR "${E2FSPROGS_SOURCE_DIR}")
  set(E2FSPROGS_URL "https://mirrors.edge.kernel.org/pub/linux/kernel/people/tytso/e2fsprogs/v1.47.4/e2fsprogs-1.47.4.tar.xz")
  set(E2FSPROGS_GIT_URL "https://git.kernel.org/pub/scm/fs/ext2/e2fsprogs.git")
  set(E2FSPROGS_REF "")
  set(E2FSPROGS_SHA256 "fd5bf388cbdbe006a3d3b318d983b2948382440acc85a87f1e7d108653e8db0b")
  if("${E2FSPROGS-RELEASE}")
    set(E2FSPROGS_RELEASE ON)
  else()
    set(E2FSPROGS_RELEASE OFF)
  endif()
  lineageostv_fetch_source(E2FSPROGS)
  add_custom_command(
    OUTPUT "${E2FSPROGS_STAMP}"
    COMMAND "${CMAKE_COMMAND}"
            -DPACKAGE=e2fsprogs -DSRC=${E2FSPROGS_SOURCE_DIR}
            -DBUILD=${LINEAGEOSTV_WORK}/tools/e2fsprogs
            -DPREFIX=${E2FSPROGS_PREFIX} -DSTAMP=${E2FSPROGS_STAMP}
            -DDEPS=${LINEAGEOSTV_DEPS}
            -P "${CMAKE_CURRENT_LIST_DIR}/build_tool.cmake"
    DEPENDS E2FSPROGS_source "${CMAKE_CURRENT_LIST_DIR}/build_tool.cmake"
    COMMENT "Building e2fsprogs"
    VERBATIM
    USES_TERMINAL)
  add_custom_target(E2FSPROGS_build DEPENDS "${E2FSPROGS_STAMP}")
else()
  add_custom_target(E2FSPROGS_build)
endif()
