# Build GNU mtools into <DIR>/install.  RELEASE=ON downloads and verifies the
# release tarball; OFF uses the latest mtools git source.
foreach(var VERSION DIR SHA256 RELEASE)
  if(NOT DEFINED ${var})
    message(FATAL_ERROR "build_mtools.cmake: ${var} is required")
  endif()
endforeach()

get_filename_component(parent "${DIR}" DIRECTORY)
set(build_home "${parent}/home")
file(MAKE_DIRECTORY "${DIR}" "${build_home}")
if(NOT RELEASE)
  set(source "${DIR}/mtools-git")
  if(NOT EXISTS "${source}/.git")
    execute_process(COMMAND "${CMAKE_COMMAND}" -E env "HOME=${build_home}"
                    git clone --depth=1 https://git.savannah.gnu.org/git/mtools.git "${source}"
                    RESULT_VARIABLE rc)
    if(NOT rc EQUAL 0)
      message(FATAL_ERROR "build_mtools.cmake: cannot clone mtools (${rc})")
    endif()
  endif()
  if(NOT EXISTS "${source}/configure")
    execute_process(COMMAND "${CMAKE_COMMAND}" -E env "HOME=${build_home}"
                    autoreconf -fi WORKING_DIRECTORY "${source}" RESULT_VARIABLE rc)
    if(NOT rc EQUAL 0)
      message(FATAL_ERROR "build_mtools.cmake: autoreconf failed (${rc})")
    endif()
  endif()
else()
  set(tarball "${DIR}/mtools-${VERSION}.tar.gz")
  if(NOT EXISTS "${tarball}")
    file(DOWNLOAD "https://ftp.gnu.org/gnu/mtools/mtools-${VERSION}.tar.gz" "${tarball}"
         TLS_VERIFY ON STATUS status)
    list(GET status 0 code)
    if(NOT code EQUAL 0)
      list(GET status 1 reason)
      message(FATAL_ERROR "build_mtools.cmake: ${reason}")
    endif()
  endif()

  file(SHA256 "${tarball}" actual)
  if(NOT actual STREQUAL SHA256)
    file(REMOVE "${tarball}")
    message(FATAL_ERROR "build_mtools.cmake: checksum mismatch for ${tarball}")
  endif()

  set(source "${DIR}/mtools-${VERSION}")
  if(NOT EXISTS "${source}")
    file(ARCHIVE_EXTRACT INPUT "${tarball}" DESTINATION "${DIR}")
  endif()
endif()

if(NOT EXISTS "${source}/configure")
  message(FATAL_ERROR "build_mtools.cmake: ${source}/configure is missing")
endif()

execute_process(COMMAND "${CMAKE_COMMAND}" -E env "HOME=${build_home}"
                ./configure "--prefix=${DIR}/install" --disable-doc
                WORKING_DIRECTORY "${source}" RESULT_VARIABLE rc)
if(NOT rc EQUAL 0)
  message(FATAL_ERROR "build_mtools.cmake: configure failed (${rc})")
endif()
execute_process(COMMAND "${CMAKE_COMMAND}" -E env "HOME=${build_home}"
                make -j4 WORKING_DIRECTORY "${source}" RESULT_VARIABLE rc)
if(NOT rc EQUAL 0)
  message(FATAL_ERROR "build_mtools.cmake: make failed (${rc})")
endif()
execute_process(COMMAND "${CMAKE_COMMAND}" -E env "HOME=${build_home}"
                make install WORKING_DIRECTORY "${source}" RESULT_VARIABLE rc)
if(NOT rc EQUAL 0)
  message(FATAL_ERROR "build_mtools.cmake: make install failed (${rc})")
endif()
