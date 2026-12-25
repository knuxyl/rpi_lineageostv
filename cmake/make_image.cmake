# Assemble a small whole-card image with the reference MBR layout:
#   p1  FAT32 boot, active  128 MiB, type 0x0c
#   p2  extended            container for the three logical partitions
#   p5  ext4 system
#   p6  ext4 vendor
#   p7  ext4 metadata        16 MiB
#   p3  ext4 userdata        the rest of the image (512 MiB placeholder)
#
# The table is MBR, not GPT.  The image is smaller than the card it is written
# to, and the kernel rejects a GPT whose backup header is not at the card's last
# sector; it then finds no partitions at all and Android cannot boot.  An MBR
# has no backup header, so the same image boots on any card and the device grows
# p3 to the card with /vendor/bin/rpi5-resize on its first boot.
foreach(var SYSTEM VENDOR BOOT OUTPUT VARIANT KERNEL WORK SFDISK MKE2FS
            E2FSCK FSCK_FAT MCOPY MTYPE TRUNCATE DD DEBUGFS)
  if(NOT DEFINED ${var})
    message(FATAL_ERROR "make_image.cmake: ${var} is required")
  endif()
endforeach()

foreach(file ${SYSTEM} ${VENDOR} ${BOOT} ${KERNEL})
  if(NOT EXISTS "${file}")
    message(FATAL_ERROR "make_image.cmake: ${file} is missing")
  endif()
endforeach()
file(SIZE "${SYSTEM}" system_bytes)
file(SIZE "${VENDOR}" vendor_bytes)
file(SIZE "${BOOT}" boot_bytes)
math(EXPR boot_size "${boot_bytes} / 512")
if(NOT boot_size EQUAL 262144)
  message(FATAL_ERROR "make_image.cmake: the boot FAT is ${boot_bytes} bytes, expected 128 MiB")
endif()
math(EXPR system_rem "${system_bytes} % 512")
math(EXPR vendor_rem "${vendor_bytes} % 512")
if(NOT system_rem EQUAL 0 OR NOT vendor_rem EQUAL 0)
  message(FATAL_ERROR "make_image.cmake: the partition images are not sector aligned")
endif()

function(align_up value out)
  math(EXPR result "(((${value}) + 2047) / 2048) * 2048")
  set(${out} ${result} PARENT_SCOPE)
endfunction()

# 1 MiB of alignment before every partition, the way the reference mkimg lays
# the card out.  A logical entry starts one sector after its own EBR, so each of
# p6 and p7 carries an EBR that the extended container holds.
set(boot_start 2048)
align_up("${boot_start} + ${boot_size}" ext_start)
math(EXPR system_size_raw "${system_bytes} / 512")
align_up(${system_size_raw} system_size)
align_up("${ext_start} + 1" system_start)
align_up("${system_start} + ${system_size}" ebr_vendor)
align_up("${ebr_vendor} + 1" vendor_start)
math(EXPR vendor_size_raw "${vendor_bytes} / 512")
align_up(${vendor_size_raw} vendor_size)
align_up("${vendor_start} + ${vendor_size}" ebr_metadata)
align_up("${ebr_metadata} + 1" metadata_start)
set(metadata_size 32768)
math(EXPR ext_len_raw "${metadata_start} + ${metadata_size} - ${ext_start}")
align_up(${ext_len_raw} ext_size)
math(EXPR userdata_start "${ext_start} + ${ext_size}")
set(userdata_size 1048576)
math(EXPR total_sectors "${userdata_start} + ${userdata_size}")
math(EXPR total_bytes "${total_sectors} * 512")

math(EXPR ext_end "${ext_start} + ${ext_size}")
if(NOT ext_end EQUAL userdata_start)
  message(FATAL_ERROR "make_image.cmake: userdata does not start at the end of the container")
endif()
math(EXPR metadata_end "${metadata_start} + ${metadata_size}")
if(metadata_end GREATER userdata_start)
  message(FATAL_ERROR "make_image.cmake: p7 does not fit the extended container")
endif()
foreach(value ${system_start} ${vendor_start} ${metadata_start} ${userdata_start}
              ${userdata_size} ${total_sectors})
  if(value GREATER 4294967295)
    message(FATAL_ERROR "make_image.cmake: the layout leaves the 32-bit LBA range")
  endif()
endforeach()

file(REMOVE "${OUTPUT}")
execute_process(COMMAND "${TRUNCATE}" -s ${total_bytes} "${OUTPUT}" RESULT_VARIABLE rc)
if(NOT rc EQUAL 0)
  message(FATAL_ERROR "make_image.cmake: cannot create ${OUTPUT}")
endif()

set(table_script "${WORK}/table.sfdisk")
file(MAKE_DIRECTORY "${WORK}")
file(WRITE "${table_script}"
  "label: dos\n"
  "label-id: 0x52415035\n"
  "unit: sectors\n"
  "\n"
  "1 : start=${boot_start}, size=${boot_size}, type=c, bootable\n"
  "2 : start=${ext_start}, size=${ext_size}, type=5\n"
  "5 : start=${system_start}, size=${system_size}, type=83\n"
  "6 : start=${vendor_start}, size=${vendor_size}, type=83\n"
  "7 : start=${metadata_start}, size=${metadata_size}, type=83\n"
  "3 : start=${userdata_start}, size=${userdata_size}, type=83\n")
execute_process(COMMAND "${SFDISK}" --no-reread --no-tell-kernel "${OUTPUT}"
                INPUT_FILE "${table_script}" RESULT_VARIABLE rc
                OUTPUT_QUIET ERROR_VARIABLE sfdisk_err)
if(NOT rc EQUAL 0)
  message(FATAL_ERROR "make_image.cmake: sfdisk failed: ${sfdisk_err}")
endif()

function(write_partition source start)
  execute_process(COMMAND "${DD}" if=${source} of=${OUTPUT} bs=512 seek=${start}
                  conv=notrunc,sparse status=none RESULT_VARIABLE rc)
  if(NOT rc EQUAL 0)
    message(FATAL_ERROR "make_image.cmake: cannot write ${source}")
  endif()
endfunction()
write_partition("${BOOT}" ${boot_start})
write_partition("${SYSTEM}" ${system_start})
write_partition("${VENDOR}" ${vendor_start})

math(EXPR metadata_offset "${metadata_start} * 512")
math(EXPR userdata_offset "${userdata_start} * 512")
execute_process(COMMAND "${MKE2FS}" -q -t ext4 -b 4096 -I 512 -F -L metadata
                -E offset=${metadata_offset} "${OUTPUT}" 4096 RESULT_VARIABLE rc)
if(NOT rc EQUAL 0)
  message(FATAL_ERROR "make_image.cmake: cannot format metadata")
endif()
# One inode per 64 KiB instead of a fixed 32768: the filesystem grows to the
# card on the first boot, and 64 KiB keeps the grown inode tables at 437 MiB on
# a 58 GiB card instead of 1.8 GiB, which is the minutes-long first boot.  The
# placeholder only carries an empty /data/media/0/Downloads directory; the
# device grows /data to the card on first boot.
set(userdata_image "${WORK}/userdata.img")
file(REMOVE "${userdata_image}")
set(userdata_tree "${WORK}/userdata-tree")
file(REMOVE_RECURSE "${userdata_tree}")
file(MAKE_DIRECTORY "${userdata_tree}/media/0/Downloads")
execute_process(COMMAND "${TRUNCATE}" -s 536870912 "${userdata_image}"
                RESULT_VARIABLE rc)
if(NOT rc EQUAL 0)
  message(FATAL_ERROR "make_image.cmake: cannot create the userdata image")
endif()
execute_process(COMMAND "${MKE2FS}" -q -t ext4 -b 4096 -I 512 -F -L userdata
                -i 65536 -J size=16 -O project,quota
                -d "${userdata_tree}" "${userdata_image}" 131072 RESULT_VARIABLE rc)
if(NOT rc EQUAL 0)
  message(FATAL_ERROR "make_image.cmake: cannot format userdata")
endif()

# mke2fs -d copies the host uid/gid and no SELinux labels.  Android expects
# /data/media to be media_rw:media_rw 0550 with media_userdir_file, and
# /data/media/0 and its contents to be media_rw:media_rw with
# media_rw_data_file (the same values vold prepares on first boot).
set(label_userdir "${WORK}/media_userdir.selinux")
set(label_rw "${WORK}/media_rw.selinux")
function(write_label_file label_file label_value)
  execute_process(COMMAND /bin/bash -c
                    "printf '%s\\0' '${label_value}' > '${label_file}'"
                  RESULT_VARIABLE rc)
  if(NOT rc EQUAL 0)
    message(FATAL_ERROR "make_image.cmake: cannot write ${label_file}")
  endif()
endfunction()
write_label_file("${label_userdir}" "u:object_r:media_userdir_file:s0")
write_label_file("${label_rw}" "u:object_r:media_rw_data_file:s0")
function(debugfs_set path field)
  execute_process(COMMAND "${DEBUGFS}" -w -R "sif \"${path}\" ${field}"
                  "${userdata_image}" RESULT_VARIABLE rc OUTPUT_QUIET ERROR_QUIET)
  if(NOT rc EQUAL 0)
    message(FATAL_ERROR "make_image.cmake: cannot set ${field} on ${path}")
  endif()
endfunction()
function(debugfs_label path label_file)
  execute_process(COMMAND "${DEBUGFS}" -w -R
                  "ea_set -f ${label_file} \"${path}\" security.selinux"
                  "${userdata_image}" RESULT_VARIABLE rc OUTPUT_QUIET ERROR_QUIET)
  if(NOT rc EQUAL 0)
    message(FATAL_ERROR "make_image.cmake: cannot label ${path}")
  endif()
endfunction()
foreach(path IN ITEMS /media /media/0 /media/0/Downloads)
  debugfs_set("${path}" "uid 1023")
  debugfs_set("${path}" "gid 1023")
endforeach()
debugfs_set("/media" "mode 040550")
debugfs_set("/media/0" "mode 040770")
debugfs_set("/media/0/Downloads" "mode 040770")
debugfs_label("/media" "${label_userdir}")
debugfs_label("/media/0" "${label_rw}")
debugfs_label("/media/0/Downloads" "${label_rw}")

execute_process(COMMAND "${DEBUGFS}" -R "ls -l /" "${userdata_image}"
                OUTPUT_VARIABLE userdata_listing RESULT_VARIABLE rc ERROR_QUIET)
if(NOT rc EQUAL 0)
  message(FATAL_ERROR "make_image.cmake: cannot list userdata")
endif()
string(REPLACE "\n" ";" userdata_lines "${userdata_listing}")
foreach(line IN LISTS userdata_lines)
  string(STRIP "${line}" line)
  if(line STREQUAL "")
    continue()
  endif()
  if(NOT line MATCHES " (\\.|\\.\\.|lost\\+found|media)$")
    message(FATAL_ERROR "make_image.cmake: userdata placeholder has unexpected entry: ${line}")
  endif()
endforeach()
foreach(path IN ITEMS /adb/magisk /adb/magisk.db /cache/magisk.log)
  execute_process(COMMAND "${DEBUGFS}" -R "stat ${path}" "${userdata_image}"
                  OUTPUT_VARIABLE userdata_stat RESULT_VARIABLE rc ERROR_QUIET)
  if(rc EQUAL 0 AND userdata_stat MATCHES "Inode:")
    message(FATAL_ERROR "make_image.cmake: userdata placeholder contains ${path}")
  endif()
endforeach()

foreach(spec IN ITEMS
        "/media|0550|media_userdir_file"
        "/media/0|0770|media_rw_data_file"
        "/media/0/Downloads|0770|media_rw_data_file")
  string(REPLACE "|" ";" parts "${spec}")
  list(GET parts 0 dir_path)
  list(GET parts 1 expected_mode)
  list(GET parts 2 expected_label)
  execute_process(COMMAND "${DEBUGFS}" -R "stat \"${dir_path}\"" "${userdata_image}"
                  OUTPUT_VARIABLE dir_stat RESULT_VARIABLE rc ERROR_QUIET)
  if(NOT rc EQUAL 0 OR NOT dir_stat MATCHES "User:[ ]+1023"
     OR NOT dir_stat MATCHES "Group:[ ]+1023"
     OR NOT dir_stat MATCHES "Mode:[ ]+${expected_mode}")
    message(FATAL_ERROR "make_image.cmake: ${dir_path} has wrong ownership or mode")
  endif()
  execute_process(COMMAND "${DEBUGFS}" -R "ea_list \"${dir_path}\"" "${userdata_image}"
                  OUTPUT_VARIABLE dir_label RESULT_VARIABLE rc ERROR_QUIET)
  if(NOT rc EQUAL 0 OR NOT dir_label MATCHES "${expected_label}")
    message(FATAL_ERROR "make_image.cmake: ${dir_path} is not labeled ${expected_label}")
  endif()
endforeach()

# mke2fs with project/quota accounting needs one clean pass so the first boot
# starts from a clean ext4 filesystem.
set(e2fsck_out "")
execute_process(COMMAND "${E2FSCK}" -f -y "${userdata_image}"
                RESULT_VARIABLE rc OUTPUT_VARIABLE e2fsck_out ERROR_VARIABLE e2fsck_out)
if(NOT rc EQUAL 0 AND NOT rc EQUAL 1)
  message(FATAL_ERROR "make_image.cmake: e2fsck cannot repair userdata quota: ${e2fsck_out}")
endif()
execute_process(COMMAND "${E2FSCK}" -f -n "${userdata_image}"
                RESULT_VARIABLE rc OUTPUT_VARIABLE e2fsck_out ERROR_VARIABLE e2fsck_out)
if(NOT rc EQUAL 0)
  message(FATAL_ERROR "make_image.cmake: userdata fails the ext4 check: ${e2fsck_out}")
endif()
execute_process(COMMAND "${DD}" if=${userdata_image} of=${OUTPUT} bs=512
                seek=${userdata_start} conv=notrunc,sparse status=none
                RESULT_VARIABLE rc)
if(NOT rc EQUAL 0)
  message(FATAL_ERROR "make_image.cmake: cannot write userdata")
endif()
file(REMOVE "${userdata_image}")

# Read the table back the way the kernel's msdos parser does: signature, the
# three primary entries, and the EBR chain that names p5, p6 and p7.
execute_process(COMMAND "${SFDISK}" --verify "${OUTPUT}" RESULT_VARIABLE rc
                OUTPUT_VARIABLE verify_out ERROR_VARIABLE verify_err)
if(NOT rc EQUAL 0 OR NOT verify_out MATCHES "No errors detected")
  message(FATAL_ERROR "make_image.cmake: the table does not verify: ${verify_out} ${verify_err}")
endif()
execute_process(COMMAND "${SFDISK}" -d "${OUTPUT}" OUTPUT_VARIABLE dump
                RESULT_VARIABLE rc)
string(REPLACE " " "" dump "${dump}")
foreach(entry
        "1:start=${boot_start},size=${boot_size},type=c,bootable"
        "2:start=${ext_start},size=${ext_size},type=5"
        "5:start=${system_start},size=${system_size},type=83"
        "6:start=${vendor_start},size=${vendor_size},type=83"
        "7:start=${metadata_start},size=${metadata_size},type=83"
        "3:start=${userdata_start},size=${userdata_size},type=83")
  if(NOT dump MATCHES "${entry}")
    message(FATAL_ERROR "make_image.cmake: the table has no ${entry}")
  endif()
endforeach()

file(READ "${OUTPUT}" signature OFFSET 510 LIMIT 2 HEX)
if(NOT signature STREQUAL "55aa")
  message(FATAL_ERROR "make_image.cmake: the MBR signature is ${signature}")
endif()
file(READ "${OUTPUT}" p1 OFFSET 446 LIMIT 5 HEX)
if(NOT p1 MATCHES "^80[0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f]0c$")
  message(FATAL_ERROR "make_image.cmake: p1 is not the active FAT32 partition (${p1})")
endif()
file(READ "${OUTPUT}" ext_type OFFSET 466 LIMIT 1 HEX)
if(NOT ext_type MATCHES "0[5f]")
  message(FATAL_ERROR "make_image.cmake: p2 is not an extended container (${ext_type})")
endif()
file(READ "${OUTPUT}" p3_type OFFSET 482 LIMIT 1 HEX)
if(NOT p3_type STREQUAL "83")
  message(FATAL_ERROR "make_image.cmake: p3 is not Linux userdata (${p3_type})")
endif()

math(EXPR metadata_magic "${metadata_offset} + 1080")
math(EXPR userdata_magic "${userdata_offset} + 1080")
file(READ "${OUTPUT}" magic OFFSET ${metadata_magic} LIMIT 2 HEX)
string(TOLOWER "${magic}" magic)
if(NOT magic STREQUAL "53ef")
  message(FATAL_ERROR "make_image.cmake: metadata is not ext4 (${magic})")
endif()
file(READ "${OUTPUT}" magic OFFSET ${userdata_magic} LIMIT 2 HEX)
string(TOLOWER "${magic}" magic)
if(NOT magic STREQUAL "53ef")
  message(FATAL_ERROR "make_image.cmake: userdata is not ext4 (${magic})")
endif()

execute_process(COMMAND "${FSCK_FAT}" -n "${BOOT}" RESULT_VARIABLE rc OUTPUT_QUIET)
if(NOT rc EQUAL 0)
  message(FATAL_ERROR "make_image.cmake: the boot FAT is not clean")
endif()
execute_process(COMMAND "${MTYPE}" -i "${BOOT}" "::/config.txt" OUTPUT_VARIABLE config
                RESULT_VARIABLE rc)
if(NOT rc EQUAL 0 OR NOT config MATCHES "vc4-kms-v3d-pi5")
  message(FATAL_ERROR "make_image.cmake: the boot config has no Pi 5 KMS overlay")
endif()
set(extracted "${WORK}/Image")
file(REMOVE "${extracted}")
execute_process(COMMAND "${MCOPY}" -n -i "${BOOT}" "::/Image" "${extracted}"
                RESULT_VARIABLE rc)
if(NOT rc EQUAL 0)
  message(FATAL_ERROR "make_image.cmake: cannot read the boot Image")
endif()
file(SHA256 "${extracted}" boot_hash)
file(SHA256 "${KERNEL}" kernel_hash)
if(NOT boot_hash STREQUAL kernel_hash)
  message(FATAL_ERROR "make_image.cmake: the boot Image is not the staged kernel")
endif()
file(REMOVE "${extracted}")

file(SIZE "${OUTPUT}" final_size)
message(STATUS "${VARIANT}: ${final_size} bytes, p1 ${boot_start}+${boot_size}, "
               "p5 ${system_start}+${system_size}, p6 ${vendor_start}+${vendor_size}, "
               "p7 ${metadata_start}+${metadata_size}, p3 ${userdata_start}+${userdata_size}")
