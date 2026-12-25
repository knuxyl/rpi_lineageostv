# Build one fetched host tool from its source tree into PREFIX.  The source
# tree is read-only; all configure, make and install work happens under BUILD.
foreach(var PACKAGE SRC BUILD PREFIX STAMP DEPS)
  if(NOT DEFINED ${var})
    message(FATAL_ERROR "build_tool.cmake: ${var} is required")
  endif()
endforeach()
if(NOT IS_DIRECTORY "${SRC}")
  message(FATAL_ERROR "build_tool.cmake: ${SRC} is missing")
endif()

file(REMOVE_RECURSE "${BUILD}")
file(MAKE_DIRECTORY "${BUILD}" "${PREFIX}")

function(run_tool)
  execute_process(COMMAND "${CMAKE_COMMAND}" -E env "HOME=${DEPS}/home" "LC_ALL=C" ${ARGN}
                  WORKING_DIRECTORY "${BUILD}" RESULT_VARIABLE rc)
  if(NOT rc EQUAL 0)
    message(FATAL_ERROR "build_tool.cmake: ${PACKAGE} command failed (${rc}): ${ARGN}")
  endif()
endfunction()

if(NOT PACKAGE STREQUAL "dtc" AND NOT EXISTS "${SRC}/configure")
  message(FATAL_ERROR
          "build_tool.cmake: ${PACKAGE} source has no configure script; RELEASE=OFF cloned source is not build-ready")
endif()

if(PACKAGE STREQUAL "coreutils")
  run_tool("${SRC}/configure" "--prefix=${PREFIX}" --disable-nls --disable-xattr
           --disable-libcap --without-selinux)
  run_tool(make -j4)
  run_tool(make install)
elseif(PACKAGE STREQUAL "util-linux")
  run_tool("${SRC}/configure" "--prefix=${PREFIX}" --disable-nls --disable-shared
           --disable-all-programs --enable-libuuid --enable-libblkid
           --enable-libsmartcols --enable-libfdisk --enable-fdisks --without-python
           --disable-bash-completion --without-udev --without-systemd)
  run_tool(make -j4 sfdisk)
  file(MAKE_DIRECTORY "${PREFIX}/bin")
  execute_process(COMMAND "${CMAKE_COMMAND}" -E copy "${BUILD}/sfdisk" "${PREFIX}/bin/sfdisk"
                  RESULT_VARIABLE rc)
  if(NOT rc EQUAL 0)
    message(FATAL_ERROR "build_tool.cmake: cannot install sfdisk")
  endif()
  file(CHMOD "${PREFIX}/bin/sfdisk"
       PERMISSIONS OWNER_READ OWNER_WRITE OWNER_EXECUTE
                   GROUP_READ GROUP_EXECUTE WORLD_READ WORLD_EXECUTE)
elseif(PACKAGE STREQUAL "e2fsprogs")
  run_tool("${SRC}/configure" "--prefix=${PREFIX}" --disable-nls --disable-uuidd
           --disable-fuse2fs --without-libarchive --enable-libuuid --enable-libblkid
           "--with-udev-rules-dir=${PREFIX}/lib/udev/rules.d"
           "--with-crond-dir=${PREFIX}/etc/cron.d"
           "--with-systemd-unit-dir=${PREFIX}/lib/systemd/system")
  run_tool(make -j4)
  run_tool(make install)
elseif(PACKAGE STREQUAL "dosfstools")
  run_tool("${SRC}/configure" "--prefix=${PREFIX}" --disable-dependency-tracking)
  run_tool(make -j4)
  run_tool(make install)
elseif(PACKAGE STREQUAL "dtc")
  execute_process(COMMAND "${CMAKE_COMMAND}" -E copy_directory "${SRC}" "${BUILD}/src"
                  RESULT_VARIABLE rc)
  if(NOT rc EQUAL 0)
    message(FATAL_ERROR "build_tool.cmake: cannot copy the dtc source tree")
  endif()
  execute_process(COMMAND "${CMAKE_COMMAND}" -E env "HOME=${DEPS}/home" "LC_ALL=C"
                          make -j4 NO_PYTHON=1 NO_YAML=1 PKG_CONFIG=true "PREFIX=${PREFIX}" install
                  WORKING_DIRECTORY "${BUILD}/src" RESULT_VARIABLE rc)
  if(NOT rc EQUAL 0)
    message(FATAL_ERROR "build_tool.cmake: dtc build failed (${rc})")
  endif()
else()
  message(FATAL_ERROR "build_tool.cmake: unknown package ${PACKAGE}")
endif()

file(WRITE "${STAMP}" "${PACKAGE} built\n")
