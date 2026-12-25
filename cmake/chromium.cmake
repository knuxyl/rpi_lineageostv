# The system WebView.  It is always built from Chromium source in
# deps/chromium and signed with the platform key; no prebuilt APK is used.
set(WEBVIEW_SRC "${CHROMIUM_DIR}/src")
set(WEBVIEW_STAGE "${LINEAGEOSTV_BUILD}/webview")
set(WEBVIEW_APK "${WEBVIEW_STAGE}/SystemWebView.apk")

add_custom_command(
  OUTPUT "${WEBVIEW_APK}"
  COMMAND "${CMAKE_COMMAND}" -E make_directory "${WEBVIEW_STAGE}"
  COMMAND "${CMAKE_COMMAND}"
          -DSRC=${WEBVIEW_SRC} -DDEPOT=${DEPOT_TOOLS_DIR}
          -DSTAGE=${WEBVIEW_STAGE}
          -DAOSP=${LINEAGEOS_DIR} -DJOBS=${LINEAGEOS_JOBS}
          -DSYNC=${CHROMIUM_GIT} -DUPDATE_DEPOT=${DEPOT_TOOLS_UPDATE}
          -DDEPS=${LINEAGEOSTV_DEPS}
          -DJAVA=${JAVA_EXECUTABLE} -DJAVA_HOME=${LINEAGEOSTV_JAVA_HOME}
          -DMCPU=${LINEAGEOSTV_MCPU}
          -DPATCH=${CMAKE_CURRENT_SOURCE_DIR}/patches/chromium/0001-target-cortex-a76-crypto.patch
          -P "${CMAKE_CURRENT_LIST_DIR}/build_chromium.cmake"
  DEPENDS "${CMAKE_CURRENT_SOURCE_DIR}/patches/chromium/0001-target-cortex-a76-crypto.patch"
          "${CMAKE_CURRENT_LIST_DIR}/build_chromium.cmake"
          "${LINEAGEOSTV_STAMPS}/sources"
          DEPOT_TOOLS_source JAVA_source
  COMMENT "Building the source WebView"
  VERBATIM
  USES_TERMINAL)

add_custom_target(chromium DEPENDS "${WEBVIEW_APK}")
