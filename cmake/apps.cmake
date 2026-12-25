# The TvRecents app is compiled from src/recents with the AOSP host tools and
# staged into the product tree before the variant packer runs.  The other apps
# (F-Droid, Aurora Store, microG and VLC) are prebuilt APKs fetched by
# source_apps.cmake.
set(APPS_STAMP "${LINEAGEOSTV_STAMPS}/apps")
file(GLOB_RECURSE LINEAGEOS_RECENTS_SOURCES CONFIGURE_DEPENDS
     "${CMAKE_CURRENT_SOURCE_DIR}/src/recents/src/*.java"
     "${CMAKE_CURRENT_SOURCE_DIR}/src/recents/res/*")

add_custom_command(
  OUTPUT "${APPS_STAMP}"
  COMMAND "${CMAKE_COMMAND}" -E make_directory "${LINEAGEOSTV_STAMPS}"
  COMMAND "${CMAKE_COMMAND}"
          -DAOSP=${LINEAGEOS_SRC} -DOUT=${LINEAGEOS_OUT}
          -DAPP=${CMAKE_CURRENT_SOURCE_DIR}/src/recents
          -DWORK=${LINEAGEOSTV_WORK}/recents -DSTAMP=${APPS_STAMP}
          -DJAVAC=${JAVAC_EXECUTABLE} -DJAR=${JAR_EXECUTABLE}
          -P "${CMAKE_CURRENT_LIST_DIR}/stage_apps.cmake"
  DEPENDS "${LINEAGEOS_BUILD_STAMP}" JAVA_source
          ${LINEAGEOS_RECENTS_SOURCES}
          "${CMAKE_CURRENT_SOURCE_DIR}/src/recents/AndroidManifest.xml"
          "${CMAKE_CURRENT_SOURCE_DIR}/src/recents/privapp-permissions-tvrecents.xml"
          "${CMAKE_CURRENT_LIST_DIR}/stage_apps.cmake"
  COMMENT "Building TvRecents and staging it into the product tree"
  VERBATIM
  USES_TERMINAL)

add_custom_target(lineageostv_apps DEPENDS "${APPS_STAMP}")
