# Apply every project patch to the LineageOS tree.  The tree is restored first,
# so a fresh build/ re-applies the set over a tree another build left patched.
set(MAP
  "device-brcm-rpi5|device/brcm/rpi5"
  "device-lineage-atv|device/lineage/atv"
  "build-make|build/make"
  "build-soong|build/soong"
  "frameworks-base|frameworks/base"
  "frameworks-native|frameworks/native"
  "external-ffmpeg-codec2|external/ffmpeg_codec2"
  "external-lfi-verifier|external/lfi/lfi-verifier"
  "external-libudev-zero|external/libudev-zero"
  "external-skia|external/skia"
  "external-google-highway|external/google-highway"
  "external-libcamera|external/libcamera"
  "external-xmp-toolkit|external/XMP-Toolkit-SDK"
  "external-mesa3d-rpi|external/mesa3d-rpi"
  "external-libpisp|external/libpisp"
  "lineage-sdk|lineage-sdk"
  "packages-apps-tvsystemui|packages/apps/TvSystemUI"
  "packages-apps-tvsettings|packages/apps/TvSettings"
  "packages-apps-catapult|packages/apps/Catapult"
  "packages-modules-bluetooth|packages/modules/Bluetooth"
  "system-core|system/core"
  "system-sepolicy|system/sepolicy"
  "system-vold|system/vold")

function(repo_for target out)
  foreach(pair IN LISTS MAP)
    string(FIND "${pair}" "|" bar)
    string(SUBSTRING "${pair}" 0 ${bar} name)
    if(name STREQUAL target)
      math(EXPR start "${bar} + 1")
      string(SUBSTRING "${pair}" ${start} -1 repo)
      set(${out} "${repo}" PARENT_SCOPE)
      return()
    endif()
  endforeach()
  set(${out} "" PARENT_SCOPE)
endfunction()

function(restore_repo repo)
  if(NOT EXISTS "${AOSP}/${repo}/.git")
    return()
  endif()
  execute_process(COMMAND git -C "${AOSP}/${repo}" checkout -- . RESULT_VARIABLE rc)
  if(NOT rc EQUAL 0)
    message(FATAL_ERROR "apply_patches.cmake: cannot restore ${repo}")
  endif()
  execute_process(COMMAND git -C "${AOSP}/${repo}" clean -fdq RESULT_VARIABLE rc)
  if(NOT rc EQUAL 0)
    message(FATAL_ERROR "apply_patches.cmake: cannot clean ${repo}")
  endif()
endfunction()

if(RESTORE)
  foreach(pair IN LISTS MAP)
    string(FIND "${pair}" "|" bar)
    math(EXPR start "${bar} + 1")
    string(SUBSTRING "${pair}" ${start} -1 repo)
    restore_repo("${repo}")
  endforeach()
  return()
endif()

foreach(var AOSP PATCHES STAMP)
  if(NOT DEFINED ${var})
    message(FATAL_ERROR "apply_patches.cmake: ${var} is required")
  endif()
endforeach()

file(GLOB target_dirs RELATIVE "${PATCHES}" "${PATCHES}/*")
list(SORT target_dirs)
message(STATUS "apply_patches: targets ${target_dirs}")
set(digest "")
foreach(target IN LISTS target_dirs)
  if(target STREQUAL "chromium" OR target STREQUAL "kernel-brcm-rpi"
     OR target STREQUAL "vlc" OR target STREQUAL "vlc-android"
     OR target STREQUAL "libvlcjni" OR target STREQUAL "medialibrary")
    continue()
  endif()
  repo_for("${target}" repo)
  message(STATUS "apply_patches: ${target} -> ${repo}")
  if(repo STREQUAL "")
    message(FATAL_ERROR "apply_patches.cmake: no repository for ${target}")
  endif()
  if(NOT EXISTS "${AOSP}/${repo}/.git")
    message(FATAL_ERROR "apply_patches.cmake: missing checkout ${AOSP}/${repo}")
  endif()
  restore_repo("${repo}")
  file(GLOB patches "${PATCHES}/${target}/*.patch")
  list(SORT patches)
  foreach(patch IN LISTS patches)
    execute_process(COMMAND git -C "${AOSP}/${repo}" apply "${patch}" RESULT_VARIABLE rc)
    if(NOT rc EQUAL 0)
      message(FATAL_ERROR "apply_patches.cmake: ${patch} does not apply to ${repo}")
    endif()
    file(SHA256 "${patch}" patch_hash)
    string(APPEND digest "${patch_hash}")
  endforeach()
endforeach()

string(SHA256 digest "${digest}")
file(WRITE "${STAMP}" "${digest}\n")
