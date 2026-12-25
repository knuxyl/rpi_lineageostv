# Pack one system image per enabled variant plus the shared boot and vendor
# partitions.  The packer uses AOSP's own build_image and file filter.

set(LINEAGEOSTV_VARIANTS "")
if(LINEAGEOSTV_VARIANT_STOCK)
  list(APPEND LINEAGEOSTV_VARIANTS stock)
endif()
if(LINEAGEOSTV_VARIANT_GAPPS_MINIMAL)
  list(APPEND LINEAGEOSTV_VARIANTS gapps-minimal)
endif()
if(LINEAGEOSTV_VARIANT_GAPPS_FULL)
  list(APPEND LINEAGEOSTV_VARIANTS gapps-full)
endif()
if(LINEAGEOSTV_VARIANT_GTV)
  list(APPEND LINEAGEOSTV_VARIANTS gtv)
endif()

set(LINEAGEOSTV_BOOT_IMAGE "${LINEAGEOSTV_PARTITIONS}/boot.img")
set(LINEAGEOSTV_VENDOR_IMAGE "${LINEAGEOSTV_PARTITIONS}/vendor.img")
set(LINEAGEOSTV_SYSTEM_IMAGES "")
foreach(variant IN LISTS LINEAGEOSTV_VARIANTS)
  list(APPEND LINEAGEOSTV_SYSTEM_IMAGES "${LINEAGEOSTV_PARTITIONS}/system-${variant}.img")
endforeach()

set(MICROG_XML_DIR "${CMAKE_CURRENT_SOURCE_DIR}/src/microg")
set(MICROG_XML_FILES
    "${MICROG_XML_DIR}/privapp-permissions-com.google.android.gms.xml"
    "${MICROG_XML_DIR}/default-permissions-com.google.android.gms.xml"
    "${MICROG_XML_DIR}/sysconfig-com.google.android.gms.xml"
    "${MICROG_XML_DIR}/microg.xml"
    "${MICROG_XML_DIR}/privapp-permissions-com.android.vending.xml"
    "${MICROG_XML_DIR}/default-permissions-com.android.vending.xml")

set(SYSTEM_GRAPH "out/combined-lineage_rpi5_tv.ninja")
set(SYSTEM_NINJA "${NINJA_EXECUTABLE}")

if(LINEAGEOSTV_VARIANTS)
  add_custom_command(
    OUTPUT "${LINEAGEOSTV_BOOT_IMAGE}" "${LINEAGEOSTV_VENDOR_IMAGE}"
           ${LINEAGEOSTV_SYSTEM_IMAGES}
    COMMAND "${CMAKE_COMMAND}"
            -DAOSP=${LINEAGEOS_SRC} -DOUT=${LINEAGEOS_OUT}
            -DPARTITIONS=${LINEAGEOSTV_PARTITIONS} -DWORK=${LINEAGEOSTV_WORK}
            -DNINJA=${SYSTEM_NINJA} -DGRAPH=${SYSTEM_GRAPH}
            "-DMTOOLS=${MTOOLS_BIN}" -DMKFS_FAT=${MKFS_FAT} -DFSCK_FAT=${FSCK_FAT}
            -DE2FSCK=${E2FSCK} -DRESIZE2FS=${RESIZE2FS} -DTRUNCATE=${TRUNCATE}
            -DDEBUGFS=${DEBUGFS} -DCP=${CP}
            -DFIRMWARE=${LINUX_FIRMWARE_DIR}
            "-DFIRMWARE_SUBDIRS=${LINUX_FIRMWARE_SUBDIRS}"
            "-DFIRMWARE_ROOT_FILES=${LINUX_FIRMWARE_ROOT_FILES}"
            -DVARIANT_STOCK=${LINEAGEOSTV_VARIANT_STOCK}
            -DVARIANT_GAPPS_MINIMAL=${LINEAGEOSTV_VARIANT_GAPPS_MINIMAL}
            -DVARIANT_GAPPS_FULL=${LINEAGEOSTV_VARIANT_GAPPS_FULL}
            -DVARIANT_GTV=${LINEAGEOSTV_VARIANT_GTV}
            -DFDROID=${FDROID_APK} -DVLC=${VLC_APK} -DAURORA=${AURORA_APK}
            -DGMSCORE=${GMSCORE_APK} -DFAKESTORE=${FAKESTORE_APK}
            -DGSFPROXY=${GSFPROXY_APK} -DMICROG_XML_DIR=${MICROG_XML_DIR}
            -DWIDEVINE_APEX=${WIDEVINE_APEX} -DWIDEVINE_APEX_NAME=${WIDEVINE_APEX_NAME}
            -DMTG_MINIMAL=${MTG_MINIMAL} -DMTG_FULL=${MTG_FULL} -DMTG_GTV=${MTG_GTV}
            -DAPPS_STAMP=${APPS_STAMP}
            -P "${CMAKE_CURRENT_LIST_DIR}/pack_variants.cmake"
    DEPENDS "${LINEAGEOS_BUILD_STAMP}" "${APPS_STAMP}"
            "${LINEAGEOS_OUT}/boot.img" "${LINEAGEOS_OUT}/vendor.img"
            "${FDROID_APK}" "${VLC_APK}" "${AURORA_APK}"
            "${GMSCORE_APK}" "${FAKESTORE_APK}" "${GSFPROXY_APK}"
            ${MICROG_XML_FILES}
            "${WIDEVINE_APEX}"
            "${MTOOLS_MCOPY}" LINUX_FIRMWARE_source
            COREUTILS_build E2FSPROGS_build DOSFSTOOLS_build
            "${CMAKE_CURRENT_LIST_DIR}/pack_variants.cmake"
    COMMENT "Packing the boot, vendor and variant system images"
    VERBATIM
    USES_TERMINAL)

  add_custom_target(lineageostv_partitions
                    DEPENDS "${LINEAGEOSTV_BOOT_IMAGE}" "${LINEAGEOSTV_VENDOR_IMAGE}"
                            ${LINEAGEOSTV_SYSTEM_IMAGES})
endif()
