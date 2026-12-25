#!/usr/bin/env bash
# Check that each GApps system image carries the recovery installer's
# /system/addon.d/30-gapps.sh and not its two template files, and that the script is
# exactly the zip's addond_head, payload file list, overrides list and addond_tail.
#
# The zip's META-INF/com/google/android/update-binary writes that script, removes
# addond_head and addond_tail and never installs them.  The image injection does the
# same at build time, so a change to either side shows up here.
set -euo pipefail

root=$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)
work="$root/tmp/gapps-addon"
rm -rf "$work"
mkdir -p "$work"

fail() {
  echo "FAIL: $*" >&2
  exit 1
}

command -v debugfs >/dev/null 2>&1 || fail "debugfs is missing"
command -v unzip >/dev/null 2>&1 || fail "unzip is missing"
command -v cmp >/dev/null 2>&1 || fail "cmp is missing"

names_of() {
  debugfs -R "ls -l $1" "$2" 2>/dev/null | awk 'NF > 6 { print $NF }'
}

stock="$root/build/partitions/system-stock.img"
[[ -f $stock ]] || fail "missing $stock"
debugfs -R "ls -l /system/addon.d" "$stock" 2>/dev/null |
  awk 'NF > 6 { print $NF }' > "$work/stock.names"
grep -qx '30-gapps.sh' "$work/stock.names" && fail "stock carries 30-gapps.sh"
grep -qx 'addond_head' "$work/stock.names" && fail "stock carries addond_head"
grep -qx 'addond_tail' "$work/stock.names" && fail "stock carries addond_tail"

zips=(
  "gapps-minimal:$root/vendor/gapps/MindTheGapps-17.0.0-arm64-ATV-minimal-20261207_040831.zip"
  "gapps-full:$root/vendor/gapps/MindTheGapps-17.0.0-arm64-ATV-full-20261207_040709.zip"
  "gtv:$root/vendor/gapps/MindTheGapps-17.0.0-arm64-ATV-gtv-20261207_041004.zip"
)

for entry in "${zips[@]}"; do
  variant=${entry%%:*}
  zip=${entry#*:}
  image="$root/build/partitions/system-$variant.img"
  [[ -f $zip ]] || fail "missing $zip"
  [[ -f $image ]] || fail "missing $image"

  names_of /system/addon.d "$image" > "$work/names"
  grep -qx '30-gapps.sh' "$work/names" || fail "$variant has no 30-gapps.sh"
  grep -qx 'addond_head' "$work/names" && fail "$variant ships addond_head"
  grep -qx 'addond_tail' "$work/names" && fail "$variant ships addond_tail"

  script="$work/$variant.sh"
  debugfs -R "cat /system/addon.d/30-gapps.sh" "$image" 2>/dev/null > "$script"
  [[ -s $script ]] || fail "$variant has an empty 30-gapps.sh"

  unzip -p "$zip" system/addon.d/addond_head > "$work/head"
  unzip -p "$zip" system/addon.d/addond_tail > "$work/tail"
  unzip -p "$zip" overrides > "$work/overrides"

  head -c "$(wc -c < "$work/head")" "$script" | cmp -s - "$work/head" ||
    fail "$variant script does not start with addond_head"
  tail -c "$(wc -c < "$work/tail")" "$script" | cmp -s - "$work/tail" ||
    fail "$variant script does not end with addond_tail"

  awk '/^list_files\(\) \{/ { f = 1; next }
       f && /^cat <<EOF$/ { l = 1; next }
       l && /^EOF$/ { exit }
       l' "$script" | sort > "$work/list"
  unzip -Z1 "$zip" |
    awk '/^system\// {
           p = substr($0, 8)
           if (p ~ /^system\//) p = substr(p, 8)
           if (p !~ /^addon\.d\//) print p
         }' | sort > "$work/expected"
  diff -u "$work/expected" "$work/list" >&2 ||
    fail "$variant payload list differs from the zip"

  awk '/^list_overrides\(\) \{/ { f = 1; next }
       f && /^cat <<EOF$/ { l = 1; next }
       l && /^EOF$/ { exit }
       l' "$script" > "$work/block"
  cmp -s "$work/block" "$work/overrides" || {
    diff -u "$work/overrides" "$work/block" >&2
    fail "$variant overrides differ from the zip"
  }
done

echo "PASS: every GApps image carries the installer's 30-gapps.sh and no template files"
