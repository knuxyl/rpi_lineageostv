# Build the partition images from the AOSP staging tree.
#
# The module/APEX closure is built once by `m`.  A variant is the same staged
# system tree with its payload copied in and the zip's overrides removed; only
# AOSP's build_image and copy rules run per variant.  The tree is restored after
# each variant, so the next one starts from the base.
foreach(var AOSP OUT PARTITIONS WORK NINJA GRAPH MTOOLS
            MKFS_FAT FSCK_FAT E2FSCK RESIZE2FS TRUNCATE DEBUGFS CP FIRMWARE
            FIRMWARE_SUBDIRS FIRMWARE_ROOT_FILES FDROID VLC AURORA GMSCORE FAKESTORE
            GSFPROXY MICROG_XML_DIR APPS_STAMP)
  if(NOT DEFINED ${var})
    message(FATAL_ERROR "pack_variants.cmake: ${var} is required")
  endif()
endforeach()

set(STAGING "${OUT}/system")
if(NOT EXISTS "${STAGING}/build.prop")
  message(FATAL_ERROR "pack_variants.cmake: ${STAGING} is not a staged system tree")
endif()

function(verify_prebuilt path sha label)
  if(NOT EXISTS "${path}")
    message(FATAL_ERROR "pack_variants.cmake: ${label} is missing at ${path}")
  endif()
  file(SHA256 "${path}" actual)
  if(NOT actual STREQUAL sha)
    message(FATAL_ERROR "pack_variants.cmake: ${label} does not match its pinned SHA-256")
  endif()
endfunction()
verify_prebuilt("${FDROID}" "dac55a0d17b1edf7e7286b48cfbd70c7c52fbb32a00af062c68830a437c47959" "F-Droid")
verify_prebuilt("${VLC}" "bea9ea0cdecfd8f461ef305d2afe5d1ac1459cfb9156acce2f615788a486de74" "VLC")
verify_prebuilt("${AURORA}" "925f1ab362c0dab909df1329599fdcbe7b8f1191b07da4f5b270091416296c1d" "Aurora Store")
verify_prebuilt("${GMSCORE}" "1094fa60ace2367ac52bd08d1bd4f33fa8144ba930e355121b28234b8ebbf382" "microG GmsCore")
verify_prebuilt("${FAKESTORE}" "3f1bde2f72bca746fbb53b61a32c2a85fcb026f886ee96d6fe9a05de9a6c6d5b" "microG FakeStore")
verify_prebuilt("${GSFPROXY}" "86891b174301f06a1c84187b545a0a2a57044c6b768f3e84e865908743349692" "GsfProxy")

function(assert_no_magisk image label)
  foreach(path IN ITEMS
          "/system/app/Magisk" "/system/priv-app/Magisk"
          "/system/product/app/Magisk" "/system/product/priv-app/Magisk"
          "/system/system_ext/app/Magisk" "/system/system_ext/priv-app/Magisk"
          "/system/bin/magisk" "/system/bin/magiskinit" "/system/bin/magiskboot"
          "/system/bin/magiskpolicy" "/system/addon.d/99-magisk.sh"
          "/system/etc/init/magisk.rc" "/system/etc/init/magiskd.rc"
          "/vendor/app/Magisk" "/vendor/priv-app/Magisk"
          "/vendor/bin/magisk" "/vendor/bin/magiskinit" "/vendor/bin/magiskboot"
          "/vendor/bin/magiskpolicy" "/vendor/etc/init/magisk.rc")
    execute_process(COMMAND "${DEBUGFS}" -R "stat ${path}" "${image}"
                    OUTPUT_VARIABLE magisk_stat RESULT_VARIABLE rc ERROR_QUIET)
    if(rc EQUAL 0 AND magisk_stat MATCHES "Inode:")
      message(FATAL_ERROR "pack_variants.cmake: ${label} must not contain Magisk (${path})")
    endif()
  endforeach()
endfunction()

set(microg_xml_files
    privapp-permissions-com.google.android.gms.xml
    default-permissions-com.google.android.gms.xml
    sysconfig-com.google.android.gms.xml
    microg.xml
    privapp-permissions-com.android.vending.xml
    default-permissions-com.android.vending.xml)
foreach(xml IN LISTS microg_xml_files)
  if(NOT EXISTS "${MICROG_XML_DIR}/${xml}")
    message(FATAL_ERROR "pack_variants.cmake: missing microG configuration file ${xml}")
  endif()
endforeach()

# VLC and microG GmsCore declare extractNativeLibs=true, but their arm64
# libraries are compressed inside the APK and PackageManager creates no native
# library directory for a system app.  Place each APK's arm64 libraries under
# its lib/arm64 directory so the loader can find them.
set(vlc_lib_names libc++_shared.so libmla.so libvlc.so libvlcjni.so)
set(vlc_unpack "${WORK}/vlc-native")
file(REMOVE_RECURSE "${vlc_unpack}")
file(MAKE_DIRECTORY "${vlc_unpack}")
file(ARCHIVE_EXTRACT INPUT "${VLC}" DESTINATION "${vlc_unpack}"
     PATTERNS "lib/arm64-v8a/*.so")
foreach(lib IN LISTS vlc_lib_names)
  if(NOT EXISTS "${vlc_unpack}/lib/arm64-v8a/${lib}")
    message(FATAL_ERROR "pack_variants.cmake: the VLC APK has no lib/arm64-v8a/${lib}")
  endif()
endforeach()
set(gmscore_lib_names
    libc++_shared.so
    libconscrypt_gmscore_jni.so
    libcronet.102.0.5005.125.so
    libimage_processing_util_jni.so
    libmapbox-gl.so
    libopencv_java4.so)
set(gmscore_unpack "${WORK}/gmscore-native")
file(REMOVE_RECURSE "${gmscore_unpack}")
file(MAKE_DIRECTORY "${gmscore_unpack}")
file(ARCHIVE_EXTRACT INPUT "${GMSCORE}" DESTINATION "${gmscore_unpack}"
     PATTERNS "lib/arm64-v8a/*.so")
foreach(lib IN LISTS gmscore_lib_names)
  if(NOT EXISTS "${gmscore_unpack}/lib/arm64-v8a/${lib}")
    message(FATAL_ERROR "pack_variants.cmake: the GmsCore APK has no lib/arm64-v8a/${lib}")
  endif()
endforeach()

# The USB Wi-Fi drivers load their firmware from /vendor/firmware or
# /system/etc/firmware at probe time.  The files are copied into the staged
# system tree and added to the image filter below.
file(MAKE_DIRECTORY "${STAGING}/etc/firmware")
set(firmware_files "")
foreach(dir IN LISTS FIRMWARE_SUBDIRS)
  if(EXISTS "${FIRMWARE}/${dir}")
    file(COPY "${FIRMWARE}/${dir}" DESTINATION "${STAGING}/etc/firmware")
    file(GLOB_RECURSE files RELATIVE "${STAGING}" LIST_DIRECTORIES false
         "${STAGING}/etc/firmware/${dir}/*")
    list(APPEND firmware_files ${files})
  endif()
endforeach()
foreach(file IN LISTS FIRMWARE_ROOT_FILES)
  if(EXISTS "${FIRMWARE}/${file}")
    file(COPY "${FIRMWARE}/${file}" DESTINATION "${STAGING}/etc/firmware")
    list(APPEND firmware_files "etc/firmware/${file}")
  endif()
endforeach()
# mt7601u requests mt7601u.bin by bare name, but linux-firmware keeps it
# under mediatek/.
if(EXISTS "${FIRMWARE}/mediatek/mt7601u.bin")
  file(COPY "${FIRMWARE}/mediatek/mt7601u.bin" DESTINATION "${STAGING}/etc/firmware")
  list(APPEND firmware_files "etc/firmware/mt7601u.bin")
endif()
if(NOT firmware_files)
  message(FATAL_ERROR "pack_variants.cmake: no firmware was copied from ${FIRMWARE}")
endif()

set(variants "")
if(VARIANT_STOCK)
  list(APPEND variants stock)
endif()
if(VARIANT_GAPPS_MINIMAL)
  list(APPEND variants gapps-minimal)
endif()
if(VARIANT_GAPPS_FULL)
  list(APPEND variants gapps-full)
endif()
if(VARIANT_GTV)
  list(APPEND variants gtv)
endif()
if(NOT variants)
  message(FATAL_ERROR "pack_variants.cmake: no variant is enabled")
endif()

# The image rules and their filter path come from AOSP's own ninja graph.
# `ninja -t commands` for a partition target prints about a gigabyte of
# dependency commands, so the wanted line is selected inside the shell: a
# regular expression over that text in CMake costs minutes and gigabytes.
function(image_command target pattern out_var)
  execute_process(COMMAND bash -c
                    "set -o pipefail; '${NINJA}' -f '${GRAPH}' -t commands '${target}' | grep -E -e '${pattern}' | tail -n 1"
                  WORKING_DIRECTORY "${AOSP}"
                  OUTPUT_VARIABLE last RESULT_VARIABLE rc)
  string(STRIP "${last}" last)
  if(NOT rc EQUAL 0 OR last STREQUAL "")
    message(FATAL_ERROR "pack_variants.cmake: ${target} has no '${pattern}' command")
  endif()
  set(${out_var} "${last}" PARENT_SCOPE)
endfunction()

set(system_rel "out/target/product/rpi5/obj/PACKAGING/system_intermediates/system.img")
set(system_copy_rel "out/target/product/rpi5/system.img")
image_command("${system_rel}" build_image build_cmd)
image_command("${system_copy_rel}" "cp[ ].*system[.]img" copy_cmd)
if(NOT build_cmd MATCHES "build_image")
  message(FATAL_ERROR "pack_variants.cmake: unexpected system image command")
endif()
string(REGEX MATCH "--input-directory-filter-file [^ ]+" filter_arg "${build_cmd}")
if(NOT filter_arg)
  message(FATAL_ERROR "pack_variants.cmake: the system image has no filter")
endif()
string(REPLACE "--input-directory-filter-file " "" filter_rel "${filter_arg}")
set(base_filter "${AOSP}/${filter_rel}")
if(NOT EXISTS "${base_filter}")
  message(FATAL_ERROR "pack_variants.cmake: ${base_filter} is missing")
endif()

file(STRINGS "${AOSP}/device/brcm/rpi5/BoardConfig.mk" size_line
     REGEX "^BOARD_SYSTEMIMAGE_PARTITION_SIZE")
string(REGEX MATCH "[0-9]+" system_size "${size_line}")
if(NOT system_size)
  message(FATAL_ERROR "pack_variants.cmake: cannot read the system image size")
endif()

# Copy one file into the staging tree, backing up a path the base already has.
set(created "")
set(removed "")
function(install_file source relative)
  set(destination "${STAGING}/${relative}")
  get_filename_component(parent "${destination}" DIRECTORY)
  file(MAKE_DIRECTORY "${parent}")
  if(EXISTS "${destination}")
    set(backup "${WORK}/${CURRENT_VARIANT}.backup/${relative}")
    get_filename_component(backup_parent "${backup}" DIRECTORY)
    file(MAKE_DIRECTORY "${backup_parent}")
    if(NOT EXISTS "${backup}")
      file(COPY_FILE "${destination}" "${backup}")
    endif()
  endif()
  file(COPY_FILE "${source}" "${destination}")
  list(APPEND created "${relative}")
  set(created "${created}" PARENT_SCOPE)
endfunction()

function(remove_path relative)
  set(path "${STAGING}/${relative}")
  if(NOT EXISTS "${path}")
    return()
  endif()
  set(backup "${WORK}/${CURRENT_VARIANT}.backup/${relative}")
  get_filename_component(parent "${backup}" DIRECTORY)
  file(MAKE_DIRECTORY "${parent}")
  file(RENAME "${path}" "${backup}")
  list(APPEND removed "${relative}")
  set(removed "${removed}" PARENT_SCOPE)
endfunction()

function(restore_variant)
  set(manifest "${WORK}/${CURRENT_VARIANT}.files")
  if(EXISTS "${manifest}")
    file(STRINGS "${manifest}" paths)
    foreach(relative IN LISTS paths)
      if(EXISTS "${STAGING}/${relative}")
        file(REMOVE "${STAGING}/${relative}")
      endif()
    endforeach()
    file(REMOVE "${manifest}")
  endif()
  set(backup "${WORK}/${CURRENT_VARIANT}.backup")
  if(EXISTS "${backup}")
    file(GLOB_RECURSE saved RELATIVE "${backup}" "${backup}/*")
    foreach(relative IN LISTS saved)
      if(IS_DIRECTORY "${backup}/${relative}")
        continue()
      endif()
      set(destination "${STAGING}/${relative}")
      get_filename_component(parent "${destination}" DIRECTORY)
      file(MAKE_DIRECTORY "${parent}")
      file(COPY_FILE "${backup}/${relative}" "${destination}")
    endforeach()
    file(REMOVE_RECURSE "${backup}")
  endif()
endfunction()

# AOSP's filter names one path per line, but a line can also hold many
# ';'-separated paths.  The file is split on both separators before it is
# filtered or sorted: an anchored regular expression on a multi-path line can
# never match one of the paths inside it.
function(trim_ext4 path)
  execute_process(COMMAND "${CP}" --sparse=always "${path}" "${path}.trim"
                  RESULT_VARIABLE rc)
  if(NOT rc EQUAL 0)
    message(FATAL_ERROR "pack_variants.cmake: cannot copy ${path}")
  endif()
  execute_process(COMMAND "${E2FSCK}" -fy "${path}.trim"
                  RESULT_VARIABLE rc OUTPUT_QUIET ERROR_QUIET)
  if(NOT (rc EQUAL 0 OR rc EQUAL 1))
    message(FATAL_ERROR "pack_variants.cmake: e2fsck failed on ${path}")
  endif()
  execute_process(COMMAND "${RESIZE2FS}" -M "${path}.trim"
                  RESULT_VARIABLE rc OUTPUT_QUIET)
  if(NOT rc EQUAL 0)
    message(FATAL_ERROR "pack_variants.cmake: resize2fs -M failed on ${path}")
  endif()
  execute_process(COMMAND "${E2FSCK}" -fn "${path}.trim"
                  RESULT_VARIABLE rc OUTPUT_QUIET)
  if(NOT rc EQUAL 0)
    message(FATAL_ERROR "pack_variants.cmake: the trimmed ${path} is not clean")
  endif()
  file(SIZE "${path}.trim" bytes)
  math(EXPR mib "(${bytes} + 1048575) / 1048576")
  execute_process(COMMAND "${TRUNCATE}" -s "${mib}M" "${path}.trim")
  file(REMOVE "${path}")
  file(RENAME "${path}.trim" "${path}")
endfunction()

# The boot FAT is repacked, never truncated: the firmware reads config.txt from
# the file tree.  128 MiB matches the reference boot partition and leaves about
# 60 MiB free above the 68 MiB payload.
set(boot_source "${OUT}/boot.img")
set(tree "${WORK}/boot-tree")
file(REMOVE_RECURSE "${tree}")
file(MAKE_DIRECTORY "${tree}")
execute_process(COMMAND "${MTOOLS}/mcopy" -s -i "${boot_source}" "::/" "${tree}"
                RESULT_VARIABLE rc)
if(NOT rc EQUAL 0)
  message(FATAL_ERROR "pack_variants.cmake: cannot read ${boot_source}")
endif()
if(NOT EXISTS "${tree}/ramdisk.img")
  message(FATAL_ERROR "pack_variants.cmake: the boot FAT has no ramdisk.img")
endif()
if(NOT EXISTS "${OUT}/ramdisk.img")
  message(FATAL_ERROR "pack_variants.cmake: ${OUT}/ramdisk.img is missing")
endif()
file(SHA256 "${tree}/ramdisk.img" boot_ramdisk_sha)
file(SHA256 "${OUT}/ramdisk.img" stock_ramdisk_sha)
if(NOT boot_ramdisk_sha STREQUAL stock_ramdisk_sha)
  message(FATAL_ERROR "pack_variants.cmake: the boot ramdisk is not the stock build output")
endif()
file(REMOVE "${PARTITIONS}/boot.img")
execute_process(COMMAND "${TRUNCATE}" -s 128M "${PARTITIONS}/boot.img" RESULT_VARIABLE rc)
execute_process(COMMAND "${MKFS_FAT}" -F 32 -n boot "${PARTITIONS}/boot.img"
                RESULT_VARIABLE rc OUTPUT_QUIET)
if(NOT rc EQUAL 0)
  message(FATAL_ERROR "pack_variants.cmake: mkfs.fat failed")
endif()
file(GLOB boot_items "${tree}/*")
execute_process(COMMAND "${MTOOLS}/mcopy" -s -i "${PARTITIONS}/boot.img"
                ${boot_items} "::/" RESULT_VARIABLE rc)
if(NOT rc EQUAL 0)
  message(FATAL_ERROR "pack_variants.cmake: cannot fill the boot FAT")
endif()
execute_process(COMMAND "${FSCK_FAT}" -n "${PARTITIONS}/boot.img"
                RESULT_VARIABLE rc OUTPUT_QUIET)
if(NOT rc EQUAL 0)
  message(FATAL_ERROR "pack_variants.cmake: the boot FAT is not clean")
endif()
# No APK belongs on the boot FAT.
execute_process(COMMAND "${MTOOLS}/mdir" -i "${PARTITIONS}/boot.img" -/ "::/"
                OUTPUT_VARIABLE boot_listing ERROR_QUIET RESULT_VARIABLE rc)
if(NOT rc EQUAL 0)
  message(FATAL_ERROR "pack_variants.cmake: cannot list the boot FAT")
endif()
if(boot_listing MATCHES "\\.[aA][pP][kK]")
  message(FATAL_ERROR "pack_variants.cmake: the boot FAT must not carry an APK")
endif()
if(boot_listing MATCHES "[mM][aA][gG][iI][sS][kK]")
  message(FATAL_ERROR "pack_variants.cmake: the boot FAT must not carry Magisk")
endif()
file(REMOVE_RECURSE "${tree}")

# The vendor image is AOSP's; patch 0026 makes it build and install the resize
# helper as a vendor module, so no repack is needed.
execute_process(COMMAND "${CP}" --sparse=always "${OUT}/vendor.img"
                "${PARTITIONS}/vendor.img" RESULT_VARIABLE rc ERROR_VARIABLE copy_err)
if(NOT rc EQUAL 0)
  message(FATAL_ERROR "pack_variants.cmake: cannot copy vendor.img from ${OUT}: ${copy_err}")
endif()

# The Widevine APEX is a prebuilt vendor package, not a module this tree builds.
# Soong rejects a PRODUCT_COPY_FILES source outside the AOSP checkout, so the
# APEX is written into the packed vendor image at /apex, exactly where a
# recovery installer puts it, before the image is trimmed.
if(NOT DEFINED WIDEVINE_APEX OR NOT EXISTS "${WIDEVINE_APEX}")
  message(FATAL_ERROR "pack_variants.cmake: the Widevine APEX is missing")
endif()
if(NOT DEFINED WIDEVINE_APEX_NAME OR WIDEVINE_APEX_NAME STREQUAL "")
  message(FATAL_ERROR "pack_variants.cmake: the Widevine APEX name is missing")
endif()
execute_process(COMMAND "${DEBUGFS}" -w -R
                "write ${WIDEVINE_APEX} /apex/${WIDEVINE_APEX_NAME}"
                "${PARTITIONS}/vendor.img" RESULT_VARIABLE widevine_rc)
if(NOT widevine_rc EQUAL 0)
  message(FATAL_ERROR "pack_variants.cmake: cannot write the Widevine APEX")
endif()
foreach(widevine_field "mode 0100644" "uid 0" "gid 0")
  execute_process(COMMAND "${DEBUGFS}" -w -R
                  "sif /apex/${WIDEVINE_APEX_NAME} ${widevine_field}"
                  "${PARTITIONS}/vendor.img" RESULT_VARIABLE widevine_rc)
  if(NOT widevine_rc EQUAL 0)
    message(FATAL_ERROR "pack_variants.cmake: cannot set ${widevine_field} on the Widevine APEX")
  endif()
endforeach()
# apexd reads every file in /vendor/apex as a vendor APEX, and a file with no
# security.selinux label is read as unlabeled: it denies the read and the boot
# ends with bootstrap-apexd-failed.  debugfs writes no extended attributes at
# all, and ea_set with a plain value stores the context without the NUL that
# SELinux requires, so the exact bytes are copied from a vendor APEX that the
# image build labeled itself, then read back.
set(widevine_label "${CMAKE_CURRENT_BINARY_DIR}/widevine-apex.selinux")
set(widevine_readback "${CMAKE_CURRENT_BINARY_DIR}/widevine-apex.selinux.readback")
file(REMOVE "${widevine_label}" "${widevine_readback}")
execute_process(COMMAND "${DEBUGFS}" -R
                "ea_get -f ${widevine_label} /apex/com.android.hardware.tv.hdmi.cec.rpi.apex security.selinux"
                "${PARTITIONS}/vendor.img" RESULT_VARIABLE widevine_rc ERROR_QUIET)
if(NOT widevine_rc EQUAL 0 OR NOT EXISTS "${widevine_label}")
  message(FATAL_ERROR "pack_variants.cmake: cannot read the vendor APEX label")
endif()
# The copied bytes are only right while the source APEX is the vendor APEX
# type; check the type by name as well, so a changed source label cannot hand
# the Widevine APEX a different context with a passing build.
execute_process(COMMAND "${DEBUGFS}" -R
                "ea_list /apex/com.android.hardware.tv.hdmi.cec.rpi.apex"
                "${PARTITIONS}/vendor.img" OUTPUT_VARIABLE widevine_source_list ERROR_QUIET)
if(NOT widevine_source_list MATCHES "vendor_apex_file")
  message(FATAL_ERROR "pack_variants.cmake: the source vendor APEX is not labeled vendor_apex_file")
endif()
execute_process(COMMAND "${DEBUGFS}" -w -R
                "ea_set -f ${widevine_label} /apex/${WIDEVINE_APEX_NAME} security.selinux"
                "${PARTITIONS}/vendor.img" RESULT_VARIABLE widevine_rc)
if(NOT widevine_rc EQUAL 0)
  message(FATAL_ERROR "pack_variants.cmake: cannot label the Widevine APEX")
endif()
execute_process(COMMAND "${DEBUGFS}" -R
                "ea_get -f ${widevine_readback} /apex/${WIDEVINE_APEX_NAME} security.selinux"
                "${PARTITIONS}/vendor.img" RESULT_VARIABLE widevine_rc ERROR_QUIET)
file(SHA256 "${widevine_label}" widevine_label_sha)
if(EXISTS "${widevine_readback}")
  file(SHA256 "${widevine_readback}" widevine_readback_sha)
else()
  set(widevine_readback_sha "missing")
endif()
if(NOT widevine_rc EQUAL 0 OR NOT widevine_readback_sha STREQUAL widevine_label_sha)
  message(FATAL_ERROR "pack_variants.cmake: the Widevine APEX label did not read back")
endif()

trim_ext4("${PARTITIONS}/vendor.img")
foreach(item /bin/rpi5-resize /etc/init/rpi5-resize.rc
             /bin/cecport /bin/cecannounce /etc/init/cecport.rc
             /apex/com.android.hardware.tv.hdmi.cec.rpi.apex
             /apex/com.google.android.widevine-15027108-cp2a.apex)
  execute_process(COMMAND "${DEBUGFS}" -R "stat ${item}" "${PARTITIONS}/vendor.img"
                  OUTPUT_VARIABLE stat_out RESULT_VARIABLE rc ERROR_QUIET)
  if(NOT rc EQUAL 0 OR NOT stat_out MATCHES "Inode:")
    message(FATAL_ERROR "pack_variants.cmake: vendor.img has no ${item}")
  endif()
endforeach()
assert_no_magisk("${PARTITIONS}/vendor.img" "vendor.img")

# A run that dies inside a variant leaves that variant's payload in the staged
# tree and its backup on disk.  Every variant's leftovers are restored before
# the first pack, so a crashed run cannot hand a modified tree to the next one
# (the next run's first variant may be a different variant).
foreach(leftover IN ITEMS stock gapps-minimal gapps-full gtv)
  set(CURRENT_VARIANT "${leftover}")
  restore_variant()
endforeach()
set(CURRENT_VARIANT "")

foreach(variant IN LISTS variants)
  set(CURRENT_VARIANT "${variant}")
  restore_variant()
  # install_file and remove_path append to these; each variant starts empty so
  # one variant's injected or removed paths never reach the next filter.
  set(created "")
  set(removed "")
  file(REMOVE_RECURSE "${WORK}/${variant}-payload")
  set(gapps "")
  set(aurora "")
  if(variant STREQUAL "gapps-minimal")
    set(gapps "${MTG_MINIMAL}")
  elseif(variant STREQUAL "gapps-full")
    set(gapps "${MTG_FULL}")
  elseif(variant STREQUAL "gtv")
    set(gapps "${MTG_GTV}")
  elseif(variant STREQUAL "stock")
    set(aurora "${AURORA}")
  endif()

  if(gapps)
    file(ARCHIVE_EXTRACT INPUT "${gapps}" DESTINATION "${WORK}/${variant}-payload")
    file(GLOB_RECURSE payload "${WORK}/${variant}-payload/system/*")
    foreach(file IN LISTS payload)
      file(RELATIVE_PATH relative "${WORK}/${variant}-payload" "${file}")
      set(destination "")
      if(relative MATCHES "^system/product/(.*)$")
        set(destination "product/${CMAKE_MATCH_1}")
      elseif(relative MATCHES "^system/system_ext/(.*)$")
        set(destination "system_ext/${CMAKE_MATCH_1}")
      elseif(relative MATCHES "^system/system/(.*)$")
        set(destination "${CMAKE_MATCH_1}")
      elseif(relative MATCHES "^system/(.*)$")
        set(destination "${CMAKE_MATCH_1}")
      endif()
      if(destination STREQUAL "" OR destination STREQUAL "build.prop"
         OR destination STREQUAL "overrides"
         OR destination MATCHES "^addon\\.d/(addond_head|addond_tail)$")
        continue()
      endif()
      install_file("${file}" "${destination}")
    endforeach()

    set(overrides "${WORK}/${variant}-payload/overrides")
    if(EXISTS "${overrides}")
      file(READ "${overrides}" text)
      string(REPLACE "\r" "" text "${text}")
      string(REPLACE "\n" ";" lines "${text}")
      foreach(name IN LISTS lines)
        string(STRIP "${name}" name)
        if(name STREQUAL "" OR name MATCHES "^#")
          continue()
        endif()
        foreach(base "" product system_ext)
          foreach(kind app priv-app)
            if(base STREQUAL "")
              set(relative "${kind}/${name}")
            else()
              set(relative "${base}/${kind}/${name}")
            endif()
            remove_path("${relative}")
          endforeach()
        endforeach()
      endforeach()
    endif()
    # A recovery flash runs the zip's update-binary, which writes
    # /system/addon.d/30-gapps.sh from the release's two templates: the head,
    # one line per payload file, the overrides list between its markers and the
    # tail.  The templates themselves are removed from the flash and are not
    # installed files.
    set(payload_system "${WORK}/${variant}-payload/system")
    if(NOT EXISTS "${payload_system}/addon.d/addond_head")
      message(FATAL_ERROR "pack_variants.cmake: ${variant} payload has no addon.d/addond_head")
    endif()
    file(READ "${payload_system}/addon.d/addond_head" addon_head)
    file(READ "${payload_system}/addon.d/addond_tail" addon_tail)
    file(GLOB_RECURSE addon_files RELATIVE "${payload_system}"
         LIST_DIRECTORIES false "${payload_system}/*")
    list(FILTER addon_files EXCLUDE REGEX "^addon\\.d/")
    list(SORT addon_files)
    set(addon_script "${addon_head}")
    foreach(entry IN LISTS addon_files)
      string(REGEX REPLACE "^system/" "" entry "${entry}")
      string(APPEND addon_script "${entry}\n")
    endforeach()
    string(APPEND addon_script "EOF\n}\n\nlist_overrides() {\ncat <<EOF\n")
    file(READ "${overrides}" addon_overrides)
    string(REPLACE "\r" "" addon_overrides "${addon_overrides}")
    string(APPEND addon_script "${addon_overrides}")
    string(APPEND addon_script "${addon_tail}")
    file(WRITE "${WORK}/${variant}-30-gapps.sh" "${addon_script}")
    file(CHMOD "${WORK}/${variant}-30-gapps.sh"
         PERMISSIONS OWNER_READ OWNER_WRITE OWNER_EXECUTE
                     GROUP_READ GROUP_EXECUTE WORLD_READ WORLD_EXECUTE)
    install_file("${WORK}/${variant}-30-gapps.sh" "addon.d/30-gapps.sh")
    file(CHMOD "${STAGING}/addon.d/30-gapps.sh"
         PERMISSIONS OWNER_READ OWNER_WRITE OWNER_EXECUTE
                     GROUP_READ GROUP_EXECUTE WORLD_READ WORLD_EXECUTE)

    # A setup wizard claims Home, and the highest priority wins: the Lineage
    # wizard (priority 9) would take Home from the payload's wizard (priority
    # 4), leaving the payload with only its network recovery screen.  So the
    # Lineage wizard is removed where the payload installs its own.
    if(EXISTS "${STAGING}/product/priv-app/SetupWraithPrebuilt/SetupWraithPrebuilt.apk")
      remove_path("system_ext/priv-app/LineageSetupWizard")
    endif()
  endif()

  install_file("${FDROID}" "product/app/F-Droid/F-Droid.apk")
  install_file("${VLC}" "product/app/VLC/VLC.apk")
  foreach(lib IN LISTS vlc_lib_names)
    install_file("${vlc_unpack}/lib/arm64-v8a/${lib}"
                 "product/app/VLC/lib/arm64/${lib}")
  endforeach()
  if(aurora)
    install_file("${aurora}" "product/app/AuroraStore/AuroraStore.apk")
    # microG is installed as privileged product apps, following LineageOS for
    # microG's product layout.  GmsCore needs privileged permissions for its
    # location provider, FakeStore pairs with it for signature spoofing, and
    # GsfProxy stays a normal product app.
    install_file("${GMSCORE}" "product/priv-app/GmsCore/GmsCore.apk")
    foreach(lib IN LISTS gmscore_lib_names)
      install_file("${gmscore_unpack}/lib/arm64-v8a/${lib}"
                   "product/priv-app/GmsCore/lib/arm64/${lib}")
    endforeach()
    install_file("${FAKESTORE}" "product/priv-app/FakeStore/FakeStore.apk")
    install_file("${GSFPROXY}" "product/app/GsfProxy/GsfProxy.apk")
    install_file("${MICROG_XML_DIR}/privapp-permissions-com.google.android.gms.xml"
                 "product/etc/permissions/privapp-permissions-com.google.android.gms.xml")
    install_file("${MICROG_XML_DIR}/privapp-permissions-com.android.vending.xml"
                 "product/etc/permissions/privapp-permissions-com.android.vending.xml")
    install_file("${MICROG_XML_DIR}/default-permissions-com.google.android.gms.xml"
                 "product/etc/default-permissions/default-permissions-com.google.android.gms.xml")
    install_file("${MICROG_XML_DIR}/default-permissions-com.android.vending.xml"
                 "product/etc/default-permissions/default-permissions-com.android.vending.xml")
    install_file("${MICROG_XML_DIR}/sysconfig-com.google.android.gms.xml"
                 "product/etc/sysconfig/sysconfig-com.google.android.gms.xml")
    install_file("${MICROG_XML_DIR}/microg.xml" "product/etc/microg.xml")
  endif()
  list(REMOVE_DUPLICATES created)
  # Record the injected paths before packing.  If build_image fails, the next
  # run's restore removes them instead of packing a half-injected tree.
  file(WRITE "${WORK}/${variant}.files" "")
  foreach(relative IN LISTS created)
    file(APPEND "${WORK}/${variant}.files" "${relative}\n")
  endforeach()

  # The filter is AOSP's list plus every staged and injected path, minus the
  # paths the zip's overrides removed.  build_image deletes anything absent.
  list(LENGTH removed removed_count)
  message(STATUS "pack_variants: ${variant} removes ${removed_count} package paths")
  # The filter is assembled as text, not as a CMake list: AOSP ships a path
  # named "bin/[", and an unmatched bracket makes list() merge every later
  # element into one string, which silently skips the sort and blank removal.
  set(raw "${WORK}/${variant}.filter.raw")
  file(WRITE "${raw}" "")
  foreach(source IN ITEMS "${base_filter}" "${OUT}/system-staged.files")
    if(EXISTS "${source}")
      file(READ "${source}" text)
      string(REPLACE "\r" "" text "${text}")
      string(REPLACE ";" "\n" text "${text}")
      file(APPEND "${raw}" "${text}\n")
    endif()
  endforeach()
  foreach(relative IN LISTS firmware_files created)
    file(APPEND "${raw}" "${relative}\n")
  endforeach()
  set(exclude_file "${WORK}/${variant}.exclude")
  file(WRITE "${exclude_file}" "")
  foreach(relative IN LISTS removed)
    string(REPLACE "\\" "\\\\" relative_re "${relative}")
    foreach(meta IN ITEMS "." "^" "$" "*" "+" "?" "(" ")" "[" "]" "{" "}" "|")
      string(REPLACE "${meta}" "\\${meta}" relative_re "${relative_re}")
    endforeach()
    file(APPEND "${exclude_file}" "^${relative_re}(/|$)\n")
  endforeach()
  set(filter "${WORK}/${variant}.filter")
  execute_process(COMMAND /bin/bash -c
                    "grep -v -E -f '${exclude_file}' '${raw}' | grep -v '^[[:space:]]*$' | sort -u > '${filter}.tmp' && mv '${filter}.tmp' '${filter}'"
                  RESULT_VARIABLE rc)
  if(NOT rc EQUAL 0)
    message(FATAL_ERROR "pack_variants.cmake: cannot build the ${variant} filter")
  endif()
  # Checked in the shell: file(STRINGS) stops at AOSP's "bin/[" path exactly
  # like build_image does, so a CMake check cannot see a later blank line.
  execute_process(COMMAND /bin/bash -c
                    "if grep -q '^[[:space:]]*$' '${filter}'; then exit 1; fi"
                  RESULT_VARIABLE rc)
  if(NOT rc EQUAL 0)
    message(FATAL_ERROR "pack_variants.cmake: ${filter} has a blank line")
  endif()

  set(pack "${build_cmd}")
  string(REPLACE "--input-directory-filter-file ${filter_rel}"
         "--input-directory-filter-file ${filter}" pack "${pack}")
  if(pack STREQUAL build_cmd)
    message(FATAL_ERROR "pack_variants.cmake: cannot attach the ${variant} filter")
  endif()
  execute_process(COMMAND /bin/bash -c "${pack}" WORKING_DIRECTORY "${AOSP}"
                  RESULT_VARIABLE rc)
  if(NOT rc EQUAL 0)
    message(FATAL_ERROR "pack_variants.cmake: packing ${variant} failed")
  endif()
  execute_process(COMMAND /bin/bash -c "${copy_cmd}" WORKING_DIRECTORY "${AOSP}"
                  RESULT_VARIABLE rc)
  if(NOT rc EQUAL 0)
    message(FATAL_ERROR "pack_variants.cmake: copying ${variant} system.img failed")
  endif()
  file(SIZE "${OUT}/system.img" bytes)
  if(NOT bytes EQUAL system_size)
    message(FATAL_ERROR "pack_variants.cmake: ${variant} system.img is ${bytes} bytes, expected ${system_size}")
  endif()

  execute_process(COMMAND "${CP}" --sparse=always "${OUT}/system.img"
                  "${PARTITIONS}/system-${variant}.img" RESULT_VARIABLE rc)
  if(NOT rc EQUAL 0)
    message(FATAL_ERROR "pack_variants.cmake: cannot copy ${variant} system.img")
  endif()
  trim_ext4("${PARTITIONS}/system-${variant}.img")
  execute_process(COMMAND "${DEBUGFS}" -R "stat /system/product/app/F-Droid/F-Droid.apk"
                  "${PARTITIONS}/system-${variant}.img" OUTPUT_VARIABLE f_droid_stat
                  RESULT_VARIABLE rc ERROR_QUIET)
  if(NOT rc EQUAL 0 OR NOT f_droid_stat MATCHES "Inode:")
    message(FATAL_ERROR "pack_variants.cmake: ${variant} has no F-Droid system app")
  endif()
  execute_process(COMMAND "${DEBUGFS}" -R "stat /system/product/app/VLC/VLC.apk"
                  "${PARTITIONS}/system-${variant}.img" OUTPUT_VARIABLE vlc_stat
                  RESULT_VARIABLE rc ERROR_QUIET)
  if(NOT rc EQUAL 0 OR NOT vlc_stat MATCHES "Inode:")
    message(FATAL_ERROR "pack_variants.cmake: ${variant} has no VLC system app")
  endif()
  foreach(lib IN LISTS vlc_lib_names)
    execute_process(COMMAND "${DEBUGFS}" -R
                    "stat /system/product/app/VLC/lib/arm64/${lib}"
                    "${PARTITIONS}/system-${variant}.img" OUTPUT_VARIABLE vlc_lib_stat
                    RESULT_VARIABLE rc ERROR_QUIET)
    if(NOT rc EQUAL 0 OR NOT vlc_lib_stat MATCHES "Inode:")
      message(FATAL_ERROR "pack_variants.cmake: ${variant} has no VLC library ${lib}")
    endif()
  endforeach()
  set(aurora_path "/system/product/app/AuroraStore/AuroraStore.apk")
  execute_process(COMMAND "${DEBUGFS}" -R "stat ${aurora_path}"
                  "${PARTITIONS}/system-${variant}.img" OUTPUT_VARIABLE app_stat
                  RESULT_VARIABLE rc ERROR_QUIET)
  if(variant STREQUAL "stock")
    if(NOT rc EQUAL 0 OR NOT app_stat MATCHES "Inode:")
      message(FATAL_ERROR "pack_variants.cmake: stock has no ${aurora_path}")
    endif()
  elseif(rc EQUAL 0 AND app_stat MATCHES "Inode:")
    message(FATAL_ERROR "pack_variants.cmake: ${variant} must not have ${aurora_path}")
  endif()
  set(microg_paths
      "/system/product/priv-app/GmsCore/GmsCore.apk"
      "/system/product/priv-app/FakeStore/FakeStore.apk"
      "/system/product/app/GsfProxy/GsfProxy.apk"
      "/system/product/etc/permissions/privapp-permissions-com.google.android.gms.xml"
      "/system/product/etc/permissions/privapp-permissions-com.android.vending.xml"
      "/system/product/etc/default-permissions/default-permissions-com.google.android.gms.xml"
      "/system/product/etc/default-permissions/default-permissions-com.android.vending.xml"
      "/system/product/etc/sysconfig/sysconfig-com.google.android.gms.xml"
      "/system/product/etc/microg.xml")
  foreach(lib IN LISTS gmscore_lib_names)
    list(APPEND microg_paths "/system/product/priv-app/GmsCore/lib/arm64/${lib}")
  endforeach()
  foreach(microg_path IN LISTS microg_paths)
    execute_process(COMMAND "${DEBUGFS}" -R "stat ${microg_path}"
                    "${PARTITIONS}/system-${variant}.img" OUTPUT_VARIABLE app_stat
                    RESULT_VARIABLE rc ERROR_QUIET)
    if(variant STREQUAL "stock")
      if(NOT rc EQUAL 0 OR NOT app_stat MATCHES "Inode:")
        message(FATAL_ERROR "pack_variants.cmake: stock has no ${microg_path}")
      endif()
    elseif(rc EQUAL 0 AND app_stat MATCHES "Inode:")
      message(FATAL_ERROR "pack_variants.cmake: ${variant} must not have ${microg_path}")
    endif()
  endforeach()
  foreach(stale_path IN ITEMS
          "/system/product/app/GmsCore"
          "/system/product/app/FakeStore"
          "/system/product/app/GmsCore/GmsCore.apk"
          "/system/product/app/FakeStore/FakeStore.apk")
    execute_process(COMMAND "${DEBUGFS}" -R "stat ${stale_path}"
                    "${PARTITIONS}/system-${variant}.img" OUTPUT_VARIABLE app_stat
                    RESULT_VARIABLE rc ERROR_QUIET)
    if(rc EQUAL 0 AND app_stat MATCHES "Inode:")
      message(FATAL_ERROR "pack_variants.cmake: ${variant} still has the unprivileged ${stale_path}")
    endif()
  endforeach()
  if(variant STREQUAL "stock")
    foreach(location_path IN ITEMS
            "/system/etc/permissions/com.android.location.provider.xml"
            "/system/framework/com.android.location.provider.jar")
      execute_process(COMMAND "${DEBUGFS}" -R "stat ${location_path}"
                      "${PARTITIONS}/system-${variant}.img" OUTPUT_VARIABLE location_stat
                      RESULT_VARIABLE rc ERROR_QUIET)
      if(NOT rc EQUAL 0 OR NOT location_stat MATCHES "Inode:")
        message(FATAL_ERROR "pack_variants.cmake: stock has no ${location_path}")
      endif()
    endforeach()
  endif()
  foreach(firmware_path IN ITEMS
          "/system/etc/firmware/rtw88/rtw8822b_fw.bin"
          "/system/etc/firmware/mt7601u.bin"
          "/system/etc/firmware/mediatek/mt7662.bin"
          "/system/etc/firmware/mediatek/mt7925/WIFI_MT7925_PATCH_MCU_1_1_hdr.bin")
    execute_process(COMMAND "${DEBUGFS}" -R "stat ${firmware_path}"
                    "${PARTITIONS}/system-${variant}.img" OUTPUT_VARIABLE fw_out
                    RESULT_VARIABLE rc ERROR_QUIET)
    if(NOT rc EQUAL 0 OR NOT fw_out MATCHES "Inode:")
      message(FATAL_ERROR "pack_variants.cmake: ${variant} has no ${firmware_path}")
    endif()
  endforeach()
  assert_no_magisk("${PARTITIONS}/system-${variant}.img" "${variant} system image")
  restore_variant()
endforeach()
