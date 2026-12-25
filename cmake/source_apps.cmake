# Vendored prebuilt application APKs used by the image.  VLC, Aurora Store,
# F-Droid and microG (GmsCore, FakeStore, GsfProxy) are not built from source;
# microG goes into the stock variant only.  Each file is verified against its
# pinned SHA-256 at configure time and is never downloaded.
set(SOURCE_APPS_DIR "${LINEAGEOSTV_VENDOR}/apps")
set(FDROID_APK "${SOURCE_APPS_DIR}/F-Droid.apk")
set(AURORA_APK "${SOURCE_APPS_DIR}/AuroraStore.apk")
set(GMSCORE_APK "${SOURCE_APPS_DIR}/GmsCore.apk")
set(FAKESTORE_APK "${SOURCE_APPS_DIR}/FakeStore.apk")
set(GSFPROXY_APK "${SOURCE_APPS_DIR}/GsfProxy.apk")
set(VLC_APK "${SOURCE_APPS_DIR}/VLC.apk")

lineageostv_vendor_file("${VLC_APK}"
  "bea9ea0cdecfd8f461ef305d2afe5d1ac1459cfb9156acce2f615788a486de74" "VLC")
lineageostv_vendor_file("${AURORA_APK}"
  "925f1ab362c0dab909df1329599fdcbe7b8f1191b07da4f5b270091416296c1d" "Aurora Store")
lineageostv_vendor_file("${FDROID_APK}"
  "dac55a0d17b1edf7e7286b48cfbd70c7c52fbb32a00af062c68830a437c47959" "F-Droid")
lineageostv_vendor_file("${GMSCORE_APK}"
  "1094fa60ace2367ac52bd08d1bd4f33fa8144ba930e355121b28234b8ebbf382" "microG GmsCore")
lineageostv_vendor_file("${FAKESTORE_APK}"
  "3f1bde2f72bca746fbb53b61a32c2a85fcb026f886ee96d6fe9a05de9a6c6d5b" "microG FakeStore")
lineageostv_vendor_file("${GSFPROXY_APK}"
  "86891b174301f06a1c84187b545a0a2a57044c6b768f3e84e865908743349692" "GsfProxy")

set(SOURCE_APP_OUTPUTS
    "${FDROID_APK}" "${AURORA_APK}" "${GMSCORE_APK}" "${FAKESTORE_APK}"
    "${GSFPROXY_APK}" "${VLC_APK}")

add_custom_target(lineageostv_source_apps DEPENDS ${SOURCE_APP_OUTPUTS})
