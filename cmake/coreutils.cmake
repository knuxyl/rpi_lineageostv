# GNU coreutils: cp, dd and truncate for the partition and card image stages.
# An explicit CP-PATH/DD-PATH/TRUNCATE-PATH or a host copy (HOST_BUILD=ON) is
# used in place; otherwise coreutils is fetched and built under deps/coreutils.
set(COREUTILS_SOURCE_DIR "${LINEAGEOSTV_DEPS}/coreutils/source")
set(COREUTILS_PREFIX "${LINEAGEOSTV_DEPS}/coreutils/install")
set(COREUTILS_STAMP "${LINEAGEOSTV_WORK}/tools/coreutils.stamp")
set(_coreutils_needs_fetch OFF)
foreach(spec IN ITEMS
        "CP|CP-PATH|cp|bin/cp"
        "DD|DD-PATH|dd|bin/dd"
        "TRUNCATE|TRUNCATE-PATH|truncate|bin/truncate")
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
    set(value "${COREUTILS_PREFIX}/${relative}")
    if(NOT EXISTS "${value}")
      set(_coreutils_needs_fetch ON)
    endif()
  elseif(NOT EXISTS "${value}")
    message(FATAL_ERROR "coreutils.cmake: ${option} does not exist: ${value}")
  endif()
  set(${out} "${value}")
endforeach()

if(_coreutils_needs_fetch)
  set(COREUTILS_DIR "${COREUTILS_SOURCE_DIR}")
  set(COREUTILS_URL "https://ftp.gnu.org/gnu/coreutils/coreutils-9.12.tar.xz")
  set(COREUTILS_GIT_URL "https://git.savannah.gnu.org/git/coreutils.git")
  set(COREUTILS_REF "")
  set(COREUTILS_SHA256 "a480198559733e9b3da999e90543ac6f888a2caa544d8d664c5a1f17e528e210")
  set(COREUTILS_SUBMODULES ON)
  if("${COREUTILS-RELEASE}")
    set(COREUTILS_RELEASE ON)
  else()
    set(COREUTILS_RELEASE OFF)
  endif()
  lineageostv_fetch_source(COREUTILS)
  add_custom_command(
    OUTPUT "${COREUTILS_STAMP}"
    COMMAND "${CMAKE_COMMAND}"
            -DPACKAGE=coreutils -DSRC=${COREUTILS_SOURCE_DIR}
            -DBUILD=${LINEAGEOSTV_WORK}/tools/coreutils
            -DPREFIX=${COREUTILS_PREFIX} -DSTAMP=${COREUTILS_STAMP}
            -DDEPS=${LINEAGEOSTV_DEPS}
            -P "${CMAKE_CURRENT_LIST_DIR}/build_tool.cmake"
    DEPENDS COREUTILS_source "${CMAKE_CURRENT_LIST_DIR}/build_tool.cmake"
    COMMENT "Building GNU coreutils"
    VERBATIM
    USES_TERMINAL)
  add_custom_target(COREUTILS_build DEPENDS "${COREUTILS_STAMP}")
else()
  add_custom_target(COREUTILS_build)
endif()
