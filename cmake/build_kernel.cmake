# Apply the kernel patches, build //common:rpi5 and stage the boot payload.
foreach(var SRC STAGE STAMP JOBS MCPU DEPS FDTGET DTC FDTOVERLAY JAVA_HOME TOOLS_PATH)
  if(NOT DEFINED ${var})
    message(FATAL_ERROR "build_kernel.cmake: ${var} is required")
  endif()
endforeach()
set(tools_prefix "")
if(NOT TOOLS_PATH STREQUAL "")
  set(tools_prefix "${TOOLS_PATH}:")
endif()

set(checker "${CMAKE_CURRENT_LIST_DIR}/../src/build/check_flags.sh")
if(NOT EXISTS "${checker}")
  message(FATAL_ERROR "build_kernel.cmake: ${checker} is missing")
endif()
file(MAKE_DIRECTORY "${DEPS}/home" "${DEPS}/cache")

# The source sync may leave the previous build's patches in the tree.  Restore
# the common project so the ordered set always applies to the manifest revision.
execute_process(COMMAND git -C "${SRC}/common" checkout -- . RESULT_VARIABLE rc)
if(NOT rc EQUAL 0)
  message(FATAL_ERROR "build_kernel.cmake: cannot restore ${SRC}/common")
endif()
execute_process(COMMAND git -C "${SRC}/common" clean -fdq RESULT_VARIABLE rc)
if(NOT rc EQUAL 0)
  message(FATAL_ERROR "build_kernel.cmake: cannot clean ${SRC}/common")
endif()

file(GLOB patches "${CMAKE_CURRENT_LIST_DIR}/../patches/kernel-brcm-rpi/*.patch")
list(SORT patches)
foreach(patch IN LISTS patches)
  # git apply rejects these line-moved kernel hunks even when the context is
  # exact, so use patch(1), which locates the context reliably.
  execute_process(COMMAND patch -p2 --batch --forward --no-backup-if-mismatch
                          -d "${SRC}/common" -i "${patch}"
                  RESULT_VARIABLE rc OUTPUT_VARIABLE patch_out ERROR_VARIABLE patch_err)
  if(NOT rc EQUAL 0)
    message(FATAL_ERROR "build_kernel.cmake: cannot apply ${patch}\n${patch_out}\n${patch_err}")
  endif()
endforeach()

# Pre-build source check: the kernel flags are injected by patched Kleaf and
# Makefile rules.  Verify those inputs before Bazel starts; the effective
# compile flags are then checked from every saved command after the build.
function(kernel_require path needle label)
  file(READ "${path}" text)
  string(FIND "${text}" "${needle}" pos)
  if(pos EQUAL -1)
    message(FATAL_ERROR "build_kernel.cmake: ${label} is missing '${needle}'")
  endif()
endfunction()
kernel_require("${SRC}/common/BUILD.bazel"
  "kcflags = [\"-mcpu=${MCPU}\", \"-O3\"]" "rpi5 kcflags")
kernel_require("${SRC}/common/arch/arm64/kernel/pi/Makefile"
  "-O3 -DDISABLE_BRANCH_PROFILING" "pi Makefile")
file(READ "${SRC}/common/arch/arm64/kernel/pi/Makefile" pi_makefile)
if(pi_makefile MATCHES "-Os -DDISABLE_BRANCH_PROFILING")
  message(FATAL_ERROR "build_kernel.cmake: pi Makefile still forces -Os")
endif()
kernel_require("${SRC}/common/arch/arm64/configs/android_rpi5_defconfig"
  "CONFIG_LTO_NONE=y" "kernel defconfig no LTO")
kernel_require("${SRC}/common/arch/arm64/Makefile"
  "-mno-global-merge" "arm64 Makefile global merge")
kernel_require("${SRC}/common/arch/arm64/kernel/vdso/Makefile"
  "CC_FLAGS_ADD_VDSO := -O3 -mcmodel=tiny" "vdso Makefile")
file(READ "${SRC}/common/arch/arm64/kernel/vdso/Makefile" vdso_makefile)
if(vdso_makefile MATCHES "CC_FLAGS_ADD_VDSO := -O2")
  message(FATAL_ERROR "build_kernel.cmake: vdso Makefile still forces -O2")
endif()
kernel_require("${SRC}/common/drivers/firmware/efi/libstub/Makefile"
  "-O3 -DDISABLE_BRANCH_PROFILING" "EFI libstub Makefile")
file(READ "${SRC}/common/drivers/firmware/efi/libstub/Makefile" libstub_makefile)
if(libstub_makefile MATCHES "-Os -DDISABLE_BRANCH_PROFILING")
  message(FATAL_ERROR "build_kernel.cmake: EFI libstub Makefile still forces -Os")
endif()
# The Jitter RNG's timing measurements must not be optimized; its source has
# an #error under __OPTIMIZE__, so these two objects stay at -O0.
kernel_require("${SRC}/common/crypto/Makefile"
  "CFLAGS_jitterentropy.o = -O0" "crypto Makefile")
kernel_require("${SRC}/common/crypto/Makefile"
  "CFLAGS_jitterentropy-fips.o := -O0" "crypto Makefile")

file(READ "${SRC}/common/crypto/Makefile" crypto_makefile)
if(crypto_makefile MATCHES "CFLAGS_jitterentropy\\.o = -O3" OR
   crypto_makefile MATCHES "CFLAGS_jitterentropy-fips\\.o := -O3")
  message(FATAL_ERROR "build_kernel.cmake: crypto Makefile optimizes jitterentropy")
endif()

execute_process(
  # The defconfig pins the Android rustc 1.91.1-dev text; put the matching
  # prebuilt toolchain first so KernelConfig keeps the Rust symbols enabled.
  COMMAND "${CMAKE_COMMAND}" -E env "HOME=${DEPS}/home"
          "XDG_CACHE_HOME=${DEPS}/cache" "LC_ALL=C"
          "PATH=${SRC}/prebuilts/rust-toolchain/linux-x86/1.91.1.p4/bin:${tools_prefix}$ENV{PATH}"
          "JAVA_HOME=${JAVA_HOME}"
          tools/bazel build --config=release --config=stamp --spawn_strategy=local
          --jobs=${JOBS} //common:rpi5
  WORKING_DIRECTORY "${SRC}"
  RESULT_VARIABLE rc)
if(NOT rc EQUAL 0)
  # A previous kernel_build rule in common/BUILD.bazel may have been changed
  # after Bazel parsed this package.  Retry once so the updated rule is seen.
  execute_process(
    COMMAND "${CMAKE_COMMAND}" -E env "HOME=${DEPS}/home"
          "XDG_CACHE_HOME=${DEPS}/cache" "LC_ALL=C"
            "PATH=${SRC}/prebuilts/rust-toolchain/linux-x86/1.91.1.p4/bin:${tools_prefix}$ENV{PATH}"
          "JAVA_HOME=${JAVA_HOME}"
            tools/bazel shutdown
    WORKING_DIRECTORY "${SRC}" RESULT_VARIABLE shutdown_rc)
  if(NOT shutdown_rc EQUAL 0)
    message(FATAL_ERROR "build_kernel.cmake: bazel shutdown failed (${shutdown_rc})")
  endif()
  execute_process(
    COMMAND "${CMAKE_COMMAND}" -E env "HOME=${DEPS}/home"
          "XDG_CACHE_HOME=${DEPS}/cache" "LC_ALL=C"
            "PATH=${SRC}/prebuilts/rust-toolchain/linux-x86/1.91.1.p4/bin:${tools_prefix}$ENV{PATH}"
          "JAVA_HOME=${JAVA_HOME}"
            tools/bazel build --config=release --config=stamp --spawn_strategy=local
            --jobs=${JOBS} //common:rpi5
    WORKING_DIRECTORY "${SRC}"
    RESULT_VARIABLE rc)
endif()
if(NOT rc EQUAL 0)
  execute_process(
    COMMAND "${CMAKE_COMMAND}" -E env "HOME=${DEPS}/home"
          "XDG_CACHE_HOME=${DEPS}/cache" "LC_ALL=C"
            "PATH=${SRC}/prebuilts/rust-toolchain/linux-x86/1.91.1.p4/bin:${tools_prefix}$ENV{PATH}"
          "JAVA_HOME=${JAVA_HOME}"
            tools/bazel shutdown
    WORKING_DIRECTORY "${SRC}" RESULT_VARIABLE shutdown_rc)
  if(NOT shutdown_rc EQUAL 0)
    message(FATAL_ERROR "build_kernel.cmake: bazel shutdown failed (${shutdown_rc}) after build failure (${rc})")
  endif()
  message(FATAL_ERROR "build_kernel.cmake: the kernel build failed (${rc})")
endif()
# The Bazel server is a Java daemon; stop it when the kernel build ends so no
# build process survives the CMake stage.
execute_process(
  COMMAND "${CMAKE_COMMAND}" -E env "HOME=${DEPS}/home"
          "XDG_CACHE_HOME=${DEPS}/cache" "LC_ALL=C"
          "PATH=${SRC}/prebuilts/rust-toolchain/linux-x86/1.91.1.p4/bin:${tools_prefix}$ENV{PATH}"
          "JAVA_HOME=${JAVA_HOME}"
          tools/bazel shutdown
  WORKING_DIRECTORY "${SRC}" RESULT_VARIABLE shutdown_rc)
if(NOT shutdown_rc EQUAL 0)
  message(FATAL_ERROR "build_kernel.cmake: bazel shutdown failed (${shutdown_rc})")
endif()

set(config "${SRC}/out/common/.config")
foreach(symbol CONFIG_BTRFS_FS CONFIG_XFS_FS CONFIG_MSDOS_PARTITION CONFIG_EFI_PARTITION
               CONFIG_ARM64_16K_PAGES CONFIG_DRM_V3D CONFIG_DRM_VC4
               CONFIG_PCI CONFIG_PCI_MSI CONFIG_PCIEPORTBUS CONFIG_PCIE_BRCMSTB
               CONFIG_NVME_CORE CONFIG_BLK_DEV_NVME
               CONFIG_LTO_NONE CONFIG_MAC80211
               CONFIG_ATH10K CONFIG_ATH10K_USB CONFIG_ATH9K_HTC
               CONFIG_MT76_USB CONFIG_MT7601U CONFIG_MT7921U
               CONFIG_RTW88 CONFIG_RTW88_USB CONFIG_RTW89 CONFIG_RTW89_USB
               CONFIG_JOYSTICK_XPAD CONFIG_JOYSTICK_XPAD_FF CONFIG_JOYSTICK_XPAD_LEDS
               CONFIG_HID_PLAYSTATION CONFIG_HID_NINTENDO CONFIG_HID_SONY
               CONFIG_HID_MICROSOFT CONFIG_HID_STEAM CONFIG_BT_HIDP
               CONFIG_INPUT_UINPUT CONFIG_INPUT_EVDEV CONFIG_USB_HID CONFIG_HIDRAW
               CONFIG_MEDIA_CEC_SUPPORT CONFIG_MEDIA_CEC_RC)
  file(STRINGS "${config}" value REGEX "^${symbol}=y$")
  if(NOT value)
    message(FATAL_ERROR "build_kernel.cmake: ${symbol}=y is missing from ${config}")
  endif()
endforeach()
file(STRINGS "${config}" lto_enabled REGEX "^CONFIG_LTO(_CLANG|_CLANG_FULL|_CLANG_THIN)?=y$")
if(lto_enabled)
  message(FATAL_ERROR "build_kernel.cmake: LTO is enabled in ${config}: ${lto_enabled}")
endif()

# Check every target C object's effective (last) optimization, CPU and LTO
# flags.  The kernel is built without LTO and Clang GlobalMerge is disabled
# so its BTF stays valid; all target C objects still take -O3 and the Pi 5 CPU.
# crypto/jitterentropy.o and its FIPS copy are the source-required -O0
# exception, because the Jitter RNG timing measurements must not be optimized.
execute_process(
  COMMAND /bin/sh "${checker}" kernel --root "${SRC}/out/common"
          --label build_kernel --mcpu "${MCPU}"
  OUTPUT_VARIABLE kernel_check_out ERROR_VARIABLE kernel_check_err RESULT_VARIABLE rc)
if(NOT rc EQUAL 0)
  message(FATAL_ERROR "build_kernel.cmake: compiler flag check failed\n${kernel_check_out}${kernel_check_err}")
endif()
string(STRIP "${kernel_check_out}" kernel_check_out)
message(STATUS "${kernel_check_out}")

set(boot "${SRC}/bazel-bin/common/rpi5")
if(NOT EXISTS "${boot}/Image")
  message(FATAL_ERROR "build_kernel.cmake: ${boot}/Image was not produced")
endif()

file(REMOVE_RECURSE "${STAGE}")
file(MAKE_DIRECTORY "${STAGE}/overlays" "${STAGE}/modules")
file(COPY "${boot}/Image" DESTINATION "${STAGE}")
file(GLOB dtbs "${boot}/*.dtb")
file(GLOB dtbos "${boot}/*.dtbo")
file(GLOB modules "${boot}/*.ko")
if(NOT modules)
  message(FATAL_ERROR "build_kernel.cmake: no kernel modules were found under ${boot}")
endif()
foreach(item IN LISTS dtbs)
  file(COPY "${item}" DESTINATION "${STAGE}")
endforeach()
foreach(item IN LISTS dtbos)
  file(COPY "${item}" DESTINATION "${STAGE}/overlays")
endforeach()
foreach(item IN LISTS modules)
  file(COPY "${item}" DESTINATION "${STAGE}/modules")
endforeach()

file(SIZE "${STAGE}/Image" image_size)
if(image_size LESS 1000000)
  message(FATAL_ERROR "build_kernel.cmake: the staged Image is too small")
endif()
file(GLOB staged_dtbs "${STAGE}/*.dtb")
if(NOT staged_dtbs)
  message(FATAL_ERROR "build_kernel.cmake: no DTB was staged")
endif()
# The Pi 5's external PCIe x1 port is the M.2 HAT port; the kernel's NVMe driver
# is built in (CONFIG_BLK_DEV_NVME=y above).  The port must be enabled in the DTB.
execute_process(COMMAND "${FDTGET}" "${STAGE}/bcm2712-rpi-5-b.dtb"
                        /axi/pcie@1000120000 status
                OUTPUT_VARIABLE pcie_status RESULT_VARIABLE rc ERROR_QUIET)
string(STRIP "${pcie_status}" pcie_status)
if(NOT rc EQUAL 0 OR NOT pcie_status STREQUAL "okay")
  message(FATAL_ERROR "build_kernel.cmake: the external PCIe port is not enabled")
endif()

file(WRITE "${STAMP}" "kernel staged\n")
