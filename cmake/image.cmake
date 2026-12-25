# Assemble one whole-card MBR image per enabled variant from the partition
# images.  The image is only as large as those partitions; the device grows
# /data to the card on its first boot.
set(MCOPY "${MTOOLS_BIN}/mcopy")
set(MTYPE "${MTOOLS_BIN}/mtype")

set(LINEAGEOSTV_WHOLE_IMAGES "")
foreach(variant IN LISTS LINEAGEOSTV_VARIANTS)
  set(image "${LINEAGEOSTV_IMAGES}/lineageostv-${LINEAGEOS_VERSION}-rpi5-${variant}.img")
  add_custom_command(
    OUTPUT "${image}"
    COMMAND "${CMAKE_COMMAND}"
            -DSYSTEM=${LINEAGEOSTV_PARTITIONS}/system-${variant}.img
            -DVENDOR=${LINEAGEOSTV_PARTITIONS}/vendor.img
            -DBOOT=${LINEAGEOSTV_PARTITIONS}/boot.img
            -DOUTPUT=${image} -DVARIANT=${variant}
            -DKERNEL=${KERNEL_STAGE}/Image
            -DWORK=${LINEAGEOSTV_WORK}/image-${variant}
            -DSFDISK=${SFDISK} -DMKE2FS=${MKE2FS}
            -DE2FSCK=${E2FSCK}
            -DFSCK_FAT=${FSCK_FAT} -DMCOPY=${MCOPY} -DMTYPE=${MTYPE}
            -DTRUNCATE=${TRUNCATE} -DDD=${DD} -DDEBUGFS=${DEBUGFS}
            -DMTOOLS=${MTOOLS_BIN}
            -P "${CMAKE_CURRENT_LIST_DIR}/make_image.cmake"
    DEPENDS "${LINEAGEOSTV_PARTITIONS}/system-${variant}.img"
            "${LINEAGEOSTV_PARTITIONS}/vendor.img"
            "${LINEAGEOSTV_PARTITIONS}/boot.img"
            "${KERNEL_STAGE}/Image"
            lineageostv_mtools
            COREUTILS_build UTIL_LINUX_build E2FSPROGS_build DOSFSTOOLS_build
            "${CMAKE_CURRENT_LIST_DIR}/make_image.cmake"
    COMMENT "Assembling ${variant}"
    VERBATIM
    USES_TERMINAL)
  list(APPEND LINEAGEOSTV_WHOLE_IMAGES "${image}")
endforeach()
