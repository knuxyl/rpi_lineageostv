#!/usr/bin/env bash
# Check the Pi 5 CPU target: -mcpu=cortex-a76+crc+crypto must enable every
# optional feature the BCM2712 implements and none that it does not.  GCC needs
# the explicit +crc+crypto because its cortex-a76 model does not imply those
# optional extensions.
set -euo pipefail

root=$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)

deps=${LINEAGEOSTV_DEPS:-}
if [ -z "$deps" ] && [ -f "$root/build/cmake/CMakeCache.txt" ]; then
  deps=$(sed -n 's/^LINEAGEOSTV_DEPS:PATH=//p' "$root/build/cmake/CMakeCache.txt" | head -n 1)
fi
deps=${deps:-"$root/deps"}

fail() {
  echo "FAIL: $*" >&2
  exit 1
}

clang=""
for candidate in "$deps"/lineageos/prebuilts/clang/host/linux-x86/clang-*/bin/clang; do
  if [[ -x $candidate ]]; then clang=$candidate; fi
done
[[ -n $clang ]] || fail "the build Clang is missing under $deps/lineageos/prebuilts/clang"

macros=$("$clang" --target=aarch64-linux-gnu -mcpu=cortex-a76+crc+crypto \
  -dM -E -x c /dev/null 2>/dev/null)

for feature in __ARM_FEATURE_AES __ARM_FEATURE_SHA2 __ARM_FEATURE_CRYPTO \
               __ARM_FEATURE_DOTPROD __ARM_FEATURE_FP16_VECTOR_ARITHMETIC \
               __ARM_FEATURE_FP16_SCALAR_ARITHMETIC __ARM_FEATURE_RCPC \
               __ARM_FEATURE_CRC32 __ARM_FEATURE_ATOMICS; do
  grep -q "^#define $feature 1$" <<<"$macros" ||
    fail "-mcpu=cortex-a76+crc+crypto does not enable $feature"
done

for absent in __ARM_FEATURE_SVE __ARM_FEATURE_SVE2 __ARM_FEATURE_BF16 \
              __ARM_FEATURE_MATMUL_INT8 __ARM_FEATURE_SHA3 __ARM_FEATURE_SM4 \
              __ARM_FEATURE_PAUTH __ARM_FEATURE_MTE; do
  if grep -q "^#define $absent" <<<"$macros"; then
    fail "-mcpu=cortex-a76+crc+crypto enables $absent, which the Pi 5 does not implement"
  fi
done

echo "PASS: -mcpu=cortex-a76+crc+crypto enables every Pi 5 feature and no absent one"
