# device-tree-compiler: dtc, fdtget and fdtoverlay.  Explicit DTC-PATH,
# FDTGET-PATH and FDTOVERLAY-PATH options or host copies (HOST_BUILD=ON) win;
# otherwise dtc is fetched and built under deps/dtc.
set(DTC_SOURCE_DIR "${LINEAGEOSTV_DEPS}/dtc/source")
set(DTC_PREFIX "${LINEAGEOSTV_DEPS}/dtc/install")
set(DTC_STAMP "${LINEAGEOSTV_WORK}/tools/dtc.stamp")
set(_dtc_needs_fetch OFF)
foreach(spec IN ITEMS
        "DTC_EXECUTABLE|DTC-PATH|dtc|bin/dtc"
        "FDTGET_EXECUTABLE|FDTGET-PATH|fdtget|bin/fdtget"
        "FDTOVERLAY_EXECUTABLE|FDTOVERLAY-PATH|fdtoverlay|bin/fdtoverlay")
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
    set(value "${DTC_PREFIX}/${relative}")
    if(NOT EXISTS "${value}")
      set(_dtc_needs_fetch ON)
    endif()
  elseif(NOT EXISTS "${value}")
    message(FATAL_ERROR "dtc.cmake: ${option} does not exist: ${value}")
  endif()
  set(${out} "${value}")
endforeach()

if(_dtc_needs_fetch)
  set(DTC_DIR "${DTC_SOURCE_DIR}")
  set(DTC_URL "https://github.com/dgibson/dtc/archive/refs/tags/v1.8.1.tar.gz")
  set(DTC_GIT_URL "https://git.kernel.org/pub/scm/utils/dtc/dtc.git")
  set(DTC_REF "")
  set(DTC_SHA256 "74b50bb19134f6562490afea53e59953dd6c4afb17e5ccb60be32221262d3390")
  if("${DTC-RELEASE}")
    set(DTC_RELEASE ON)
  else()
    set(DTC_RELEASE OFF)
  endif()
  lineageostv_fetch_source(DTC)
  add_custom_command(
    OUTPUT "${DTC_STAMP}"
    COMMAND "${CMAKE_COMMAND}"
            -DPACKAGE=dtc -DSRC=${DTC_SOURCE_DIR}
            -DBUILD=${LINEAGEOSTV_WORK}/tools/dtc
            -DPREFIX=${DTC_PREFIX} -DSTAMP=${DTC_STAMP}
            -DDEPS=${LINEAGEOSTV_DEPS}
            -P "${CMAKE_CURRENT_LIST_DIR}/build_tool.cmake"
    DEPENDS DTC_source "${CMAKE_CURRENT_LIST_DIR}/build_tool.cmake"
    COMMENT "Building device-tree-compiler"
    VERBATIM
    USES_TERMINAL)
  add_custom_target(DTC_build DEPENDS "${DTC_STAMP}")
else()
  add_custom_target(DTC_build)
endif()
