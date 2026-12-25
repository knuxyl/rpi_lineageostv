# GNU mtools, built from the release tarball or the latest git source.  The
# device tree's boot-image rule writes the FAT with mkfs.fat/mmd/mcopy, and
# mtools is not part of AOSP.  MTOOLS-PATH points at an existing install.
set(MTOOLS_VERSION "4.0.48" CACHE STRING "GNU mtools release version")
set(MTOOLS_SHA256 "88f273c6629ad5464482e98a9980727f585eead8736c50717c95e36f05ca05dc"
    CACHE STRING "mtools tarball SHA-256")

set(MTOOLS_PREFIX "")
set(MTOOLS_BIN "")
if(NOT "${MTOOLS-PATH}" STREQUAL "")
  if(EXISTS "${MTOOLS-PATH}/bin/mcopy")
    set(MTOOLS_PREFIX "${MTOOLS-PATH}")
    set(MTOOLS_BIN "${MTOOLS-PATH}/bin")
  elseif(EXISTS "${MTOOLS-PATH}/mcopy")
    set(MTOOLS_BIN "${MTOOLS-PATH}")
    if("${MTOOLS-PATH}" MATCHES "/bin$")
      get_filename_component(MTOOLS_PREFIX "${MTOOLS-PATH}" DIRECTORY)
    else()
      set(MTOOLS_PREFIX "${MTOOLS-PATH}")
    endif()
  else()
    message(FATAL_ERROR "mtools.cmake: MTOOLS-PATH has no mcopy: ${MTOOLS-PATH}")
  endif()
elseif(HOST_BUILD)
  find_program(LINEAGEOSTV_HOST_MCOPY mcopy)
  if(LINEAGEOSTV_HOST_MCOPY)
    get_filename_component(mtools_bin "${LINEAGEOSTV_HOST_MCOPY}" DIRECTORY)
    if(EXISTS "${mtools_bin}/mmd" AND EXISTS "${mtools_bin}/mdir"
       AND EXISTS "${mtools_bin}/mtype")
      set(MTOOLS_BIN "${mtools_bin}")
      get_filename_component(mtools_parent "${mtools_bin}" DIRECTORY)
      if(mtools_bin MATCHES "/bin$")
        set(MTOOLS_PREFIX "${mtools_parent}")
      else()
        set(MTOOLS_PREFIX "${mtools_bin}")
      endif()
    endif()
  endif()
endif()

if(MTOOLS_BIN STREQUAL "")
  set(MTOOLS_DIR "${LINEAGEOSTV_DEPS}/mtools")
  set(MTOOLS_PREFIX "${MTOOLS_DIR}/install")
  set(MTOOLS_BIN "${MTOOLS_PREFIX}/bin")
  set(MTOOLS_MCOPY "${MTOOLS_BIN}/mcopy")
  if(NOT EXISTS "${MTOOLS_MCOPY}")
    add_custom_command(
      OUTPUT "${MTOOLS_MCOPY}"
      COMMAND "${CMAKE_COMMAND}"
              -DVERSION=${MTOOLS_VERSION} -DDIR=${MTOOLS_DIR} -DSHA256=${MTOOLS_SHA256}
              -DRELEASE=${MTOOLS-RELEASE}
              -P "${CMAKE_CURRENT_LIST_DIR}/build_mtools.cmake"
      COMMENT "Building GNU mtools"
      VERBATIM
      USES_TERMINAL)
  endif()
else()
  set(MTOOLS_MCOPY "${MTOOLS_BIN}/mcopy")
  message(STATUS "Using GNU mtools at ${MTOOLS_BIN}")
endif()

add_custom_target(lineageostv_mtools DEPENDS "${MTOOLS_MCOPY}")
