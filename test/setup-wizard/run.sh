#!/usr/bin/env bash
# A fresh data partition must start unprovisioned, and each image must carry
# exactly one setup wizard: the Lineage wizard on stock, SetupWraith wherever a
# GApps payload installs it, and never the TvProvision stub.
set -euo pipefail

cd "$(dirname "$0")/../.."

deps=${LINEAGEOSTV_DEPS:-}
if [ -z "$deps" ] && [ -f build/cmake/CMakeCache.txt ]; then
  deps=$(sed -n 's/^LINEAGEOSTV_DEPS:PATH=//p' build/cmake/CMakeCache.txt | head -n 1)
fi
deps=${deps:-deps}

AAPT2=${AAPT2:-$deps/lineageos/out/host/linux-x86/bin/aapt2}
DEBUGFS=${DEBUGFS:-debugfs}
WORK=tmp/setup-wizard

fail() {
  echo "FAIL: $*" >&2
  exit 1
}

[ -x "$AAPT2" ] || fail "no aapt2 at $AAPT2"
command -v "$DEBUGFS" >/dev/null || fail "no $DEBUGFS"
[ -f build/partitions/vendor.img ] || fail "no build/partitions/vendor.img"

rm -rf "$WORK"
mkdir -p "$WORK"

exists() {
  "$DEBUGFS" -R "stat $2" "$1" 2>/dev/null | grep -q "Inode:"
}

overlay="$WORK/SettingsProviderTvRpiOverlay.apk"
"$DEBUGFS" -R "dump /overlay/SettingsProviderTvRpiOverlay.apk $PWD/$overlay" \
  build/partitions/vendor.img >/dev/null 2>&1 || true
[ -s "$overlay" ] || fail "vendor.img has no /overlay/SettingsProviderTvRpiOverlay.apk"
"$AAPT2" dump resources "$overlay" > "$WORK/overlay.txt" 2>&1 \
  || fail "cannot read the SettingsProvider overlay"
for name in def_device_provisioned def_user_setup_complete; do
  value=$(grep -A1 "bool/$name" "$WORK/overlay.txt" | tail -1 | tr -d '[:space:]')
  [ "$value" = "()false" ] || fail "$name is '$value' in the TV overlay, not '()false'"
done

for variant in stock gapps-minimal gapps-full gtv; do
  image="build/partitions/system-$variant.img"
  [ -f "$image" ] || fail "no $image"
  if exists "$image" system/product/priv-app/TvProvision; then
    fail "$variant still ships the TvProvision stub"
  fi
  if [ "$variant" = stock ]; then
    if ! exists "$image" system/system_ext/priv-app/LineageSetupWizard; then
      fail "stock carries no setup wizard"
    fi
    if exists "$image" system/product/priv-app/SetupWraithPrebuilt; then
      fail "stock ships SetupWraith"
    fi
  else
    if ! exists "$image" system/product/priv-app/SetupWraithPrebuilt; then
      fail "$variant carries no SetupWraith"
    fi
    if exists "$image" system/system_ext/priv-app/LineageSetupWizard; then
      fail "$variant still ships LineageSetupWizard beside SetupWraith"
    fi
  fi
done

wizard_apk() { # image in-image path host path
  "$DEBUGFS" -R "dump $2 $PWD/$3" "$1" >/dev/null 2>&1 || true
  [ -s "$3" ] || fail "cannot read $2 from $1"
}

wizard_apk build/partitions/system-stock.img \
  /system/system_ext/priv-app/LineageSetupWizard/LineageSetupWizard.apk \
  "$WORK/stock-wizard.apk"
"$AAPT2" dump xmltree "$WORK/stock-wizard.apk" --file AndroidManifest.xml \
  > "$WORK/stock-wizard.txt" 2>&1 || fail "cannot read the stock wizard manifest"
grep -q 'android.intent.category.HOME' "$WORK/stock-wizard.txt" \
  || fail "the stock wizard does not claim Home"

wizard_apk build/partitions/system-gtv.img \
  /system/product/priv-app/SetupWraithPrebuilt/SetupWraithPrebuilt.apk \
  "$WORK/gtv-wizard.apk"
"$AAPT2" dump xmltree "$WORK/gtv-wizard.apk" --file AndroidManifest.xml \
  > "$WORK/gtv-wizard.txt" 2>&1 || fail "cannot read the GTV wizard manifest"
grep -q 'android.intent.category.HOME' "$WORK/gtv-wizard.txt" \
  || fail "the GTV wizard does not claim Home"
grep -q 'android.intent.category.SETUP_WIZARD' "$WORK/gtv-wizard.txt" \
  || fail "the GTV wizard has no SETUP_WIZARD category"

echo "PASS: a fresh data partition starts unprovisioned and every image carries one Home wizard"
