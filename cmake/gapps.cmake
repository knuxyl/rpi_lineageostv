# Vendored MindTheGapps zips.  Each enabled variant's zip is verified against
# its pinned SHA-256 at configure time; the CMake packer extracts it directly,
# so no script owns the injection and nothing is downloaded.
set(MTG_DIR "${LINEAGEOSTV_VENDOR}/gapps")
set(MTG_MINIMAL "${MTG_DIR}/MindTheGapps-17.0.0-arm64-ATV-minimal-20261207_040831.zip")
set(MTG_FULL "${MTG_DIR}/MindTheGapps-17.0.0-arm64-ATV-full-20261207_040709.zip")
set(MTG_GTV "${MTG_DIR}/MindTheGapps-17.0.0-arm64-ATV-gtv-20261207_041004.zip")

function(ensure_gapps path expected label enabled)
  if(NOT enabled)
    return()
  endif()
  lineageostv_vendor_file("${path}" "${expected}" "${label}")
endfunction()

ensure_gapps("${MTG_MINIMAL}"
             "443fbb96cc8850ad207453d48fbd64c8c4a7df0443bc2c555fdc945b0f6c31d0"
             "the minimal GApps zip" ${LINEAGEOSTV_VARIANT_GAPPS_MINIMAL})
ensure_gapps("${MTG_FULL}"
             "2761986de7a88e0561c352b4f7d957dd5433e2be92de944a7edf1958d6295c65"
             "the full GApps zip" ${LINEAGEOSTV_VARIANT_GAPPS_FULL})
ensure_gapps("${MTG_GTV}"
             "3fd004a84e7f0df6b3c46cb3583ed23c29d7bc7fbbb0e7c5f8f1d9d89fdfee8d"
             "the GTV GApps zip" ${LINEAGEOSTV_VARIANT_GTV})
