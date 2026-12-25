# Ninja.  An explicit NINJA-PATH wins; with HOST_BUILD=ON a host ninja is used
# when present; otherwise the release binary (NINJA-RELEASE=ON, the default) or
# the source clone (OFF) is fetched/built into deps/ninja before CMake needs it
# as the generator program.
set(NINJA_EXECUTABLE "")
if(NOT "${NINJA-PATH}" STREQUAL "")
  if(NOT EXISTS "${NINJA-PATH}")
    message(FATAL_ERROR "ninja.cmake: NINJA-PATH does not exist: ${NINJA-PATH}")
  endif()
  set(NINJA_EXECUTABLE "${NINJA-PATH}")
elseif(HOST_BUILD)
  find_program(LINEAGEOSTV_HOST_NINJA ninja)
  if(LINEAGEOSTV_HOST_NINJA)
    set(NINJA_EXECUTABLE "${LINEAGEOSTV_HOST_NINJA}")
  endif()
endif()
if(NINJA_EXECUTABLE STREQUAL "")
  set(NINJA_EXECUTABLE "${LINEAGEOSTV_DEPS}/ninja/ninja")
  if("${NINJA-RELEASE}")
    set(_ninja_release ON)
  else()
    set(_ninja_release OFF)
  endif()
  execute_process(
    COMMAND "${CMAKE_COMMAND}"
            -DDIR=${LINEAGEOSTV_DEPS}/ninja -DOUTPUT=${NINJA_EXECUTABLE}
            -DRELEASE=${_ninja_release}
            -DURL=https://github.com/ninja-build/ninja/releases/download/v1.13.2/ninja-linux.zip
            -DSHA256=5749cbc4e668273514150a80e387a957f933c6ed3f5f11e03fb30955e2bbead6
            -DGIT_URL=https://github.com/ninja-build/ninja.git
            -DDEPS=${LINEAGEOSTV_DEPS}
            -P "${CMAKE_CURRENT_LIST_DIR}/fetch_ninja.cmake"
    RESULT_VARIABLE rc)
  if(NOT rc EQUAL 0 OR NOT EXISTS "${NINJA_EXECUTABLE}")
    message(FATAL_ERROR "ninja.cmake: cannot fetch or build Ninja into ${NINJA_EXECUTABLE}")
  endif()
endif()
if(NOT EXISTS "${NINJA_EXECUTABLE}")
  message(FATAL_ERROR "ninja.cmake: NINJA-PATH does not exist: ${NINJA_EXECUTABLE}")
endif()
if(EXISTS "${NINJA_EXECUTABLE}" AND NOT IS_DIRECTORY "${NINJA_EXECUTABLE}")
  execute_process(COMMAND "${NINJA_EXECUTABLE}" --version
                  RESULT_VARIABLE ninja_rc OUTPUT_QUIET ERROR_QUIET)
  if(NOT ninja_rc EQUAL 0)
    message(FATAL_ERROR "ninja.cmake: NINJA-PATH is not a working ninja: ${NINJA_EXECUTABLE}")
  endif()
endif()
if(NOT HOST_BUILD AND CMAKE_GENERATOR STREQUAL "Ninja"
   AND NOT CMAKE_MAKE_PROGRAM STREQUAL NINJA_EXECUTABLE)
  set(CMAKE_MAKE_PROGRAM "${NINJA_EXECUTABLE}" CACHE FILEPATH "Ninja executable" FORCE)
endif()
add_custom_target(NINJA_source)
message(STATUS "Using Ninja at ${NINJA_EXECUTABLE}")
