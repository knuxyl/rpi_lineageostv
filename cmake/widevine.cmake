# Widevine L3.  The only Widevine CDM available for the Pi 5 is Google's
# Level 3 AIDL HAL APEX.  L1 needs a TEE-backed keybox and a Widevine trusted
# application, which this board does not have, so the build ships L3.
# The zip is vendored and its hash and the APEX inside it are pinned; a changed
# payload fails configure and nothing is downloaded.
set(WIDEVINE_ZIP "${LINEAGEOSTV_VENDOR}/widevine/KonstaKANG-rpi-widevine-17.zip")
set(WIDEVINE_APEX_NAME "com.google.android.widevine-15027108-cp2a.apex")
set(WIDEVINE_ZIP_SHA256 "fdd225c8704f35876d5f32dd6457b152ca56738cbbfc3373c00978e7a1914b66")
set(WIDEVINE_APEX_SHA256 "5c8ce7ca86d527baf07811eeae0f2580b42de9bbd2a57a1d8095f874eaee6567")

lineageostv_vendor_file("${WIDEVINE_ZIP}" "${WIDEVINE_ZIP_SHA256}" "the Widevine zip")

set(WIDEVINE_DIR "${CMAKE_BINARY_DIR}/widevine")
file(MAKE_DIRECTORY "${WIDEVINE_DIR}")
file(ARCHIVE_EXTRACT INPUT "${WIDEVINE_ZIP}" DESTINATION "${WIDEVINE_DIR}"
     PATTERNS "vendor/apex/${WIDEVINE_APEX_NAME}")
set(WIDEVINE_APEX "${WIDEVINE_DIR}/vendor/apex/${WIDEVINE_APEX_NAME}")
if(NOT EXISTS "${WIDEVINE_APEX}")
  message(FATAL_ERROR "widevine.cmake: ${WIDEVINE_APEX_NAME} is not in the zip")
endif()
file(SHA256 "${WIDEVINE_APEX}" widevine_apex_sha256)
if(NOT widevine_apex_sha256 STREQUAL WIDEVINE_APEX_SHA256)
  message(FATAL_ERROR "widevine.cmake: the Widevine APEX does not match its pinned SHA-256")
endif()
