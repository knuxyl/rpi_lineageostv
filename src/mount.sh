#!/bin/bash
set -euo pipefail

# The sudoers entry covers this script; re-exec through it so callers do not
# need to put sudo on the command line themselves.
if [ "$(id -u)" -ne 0 ]; then
  exec sudo -n "$(readlink -f "$0")" "$@"
fi

# Read-only mounts of the flashed LineageOS card, for inspecting its partitions.
# Invoked through the owner's sudoers entry, so the mount, mkdir and copy run as
# root. The device defaults to /dev/sdl; pass a disk name or path (sdk or
# /dev/sdk) to inspect a different card. Every mount is read-only.
#
# --copy moves one root-only path out of /data (for example a daemon log) into
# tmp, owned by the caller, so it can be read without elevation.
base="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/tmp"
mount_dirs=(sd-boot sd-system sd-vendor sd-metadata sd-data)
owner="${SUDO_UID:-0}:${SUDO_GID:-0}"

unmount_all() {
  local dir
  for dir in "${mount_dirs[@]}"; do
    if mountpoint -q "$base/$dir"; then umount "$base/$dir"; fi
  done
}

if [ "${1:-}" = "--umount" ]; then
  unmount_all
  for dir in "${mount_dirs[@]}"; do
    rmdir "$base/$dir" 2>/dev/null || true
  done
  exit 0
fi

# --clean removes all scratch in tmp after unmounting the card mounts.
if [ "${1:-}" = "--clean" ]; then
  [ "$#" -eq 1 ] || { echo "mount.sh: --clean takes no arguments" >&2; exit 2; }
  [ -d "$base" ] && [ ! -L "$base" ] || { echo "mount.sh: unsafe tmp path $base" >&2; exit 1; }
  unmount_all
  if ! mount_targets=$(findmnt -rno TARGET) || [ -z "$mount_targets" ]; then
    echo "mount.sh: cannot list mounts to verify $base is unmounted" >&2
    exit 1
  fi
  while IFS= read -r target; do
    case "$target" in
      "$base"|"$base"/*)
        echo "mount.sh: a mount remains at $target" >&2
        exit 1
        ;;
    esac
  done <<< "$mount_targets"
  find "$base" -mindepth 1 -maxdepth 1 -exec rm -rf -- {} +
  exit 0
fi

# --gpt DEVICE copies the partition tables and the tools' verdicts into tmp/gpt so a
# GPT card can be validated without writing to it or keeping root open.
if [ "${1:-}" = "--gpt" ]; then
  disk=${2:?usage: mount.sh --gpt <device>}
  case "$disk" in /dev/*) ;; *) disk=/dev/$disk ;; esac
  [ -b "$disk" ] || { echo "mount.sh: $disk is not a block device" >&2; exit 1; }
  out=$base/gpt
  rm -rf "$out"
  mkdir -p "$out"
  sectors=$(cat "/sys/class/block/${disk##*/}/size")
  echo "$sectors" > "$out/sectors.txt"
  dd if="$disk" of="$out/primary.bin" bs=512 count=34 status=none
  dd if="$disk" of="$out/backup.bin" bs=512 skip=$((sectors - 33)) count=33 status=none
  dd if="$disk" of="$out/mbr.bin" bs=512 count=1 status=none
  sfdisk -d "$disk" > "$out/sfdisk.txt" 2>&1 || true
  sgdisk -v "$disk" > "$out/sgdisk.txt" 2>&1 || true
  chown -R -- "$owner" "$out"
  exit 0
fi

if [ "${1:-}" = "--copy" ]; then
  [ "$#" -eq 3 ] || { echo "mount.sh: usage: mount.sh --copy <data-relative-path> <tmp-relative-dest>" >&2; exit 2; }
  rel=$2
  dest=$3
  case "$rel" in /*|*..*) echo "mount.sh: bad path $rel" >&2; exit 2 ;; esac
  case "$dest" in /*|*..*) echo "mount.sh: bad destination $dest" >&2; exit 2 ;; esac
  if ! mountpoint -q "$base/sd-data"; then
    echo "mount.sh: tmp/sd-data is not mounted; mount the card first" >&2
    exit 1
  fi
  src_path="$base/sd-data/$rel"
  if [ ! -e "$src_path" ]; then
    echo "mount.sh: $src_path does not exist" >&2
    exit 1
  fi
  src="$(realpath -e -- "$src_path")"
  case "$src" in
    "$base/sd-data/"*) ;;
    *) echo "mount.sh: source escapes $base/sd-data" >&2; exit 2 ;;
  esac
  dest_abs="$(realpath -m -- "$base/$dest")"
  case "$dest_abs" in
    "$base"/*) ;;
    *) echo "mount.sh: destination escapes $base" >&2; exit 2 ;;
  esac
  parent="$(dirname "$dest_abs")"
  created=()
  probe="$parent"
  while [ ! -d "$probe" ]; do
    created+=("$probe")
    probe="$(dirname "$probe")"
  done
  mkdir -p -- "$parent"
  for dir in "${created[@]}"; do
    chown -- "$owner" "$dir"
  done
  cp -a -- "$src" "$dest_abs"
  chown -R -- "$owner" "$dest_abs"
  exit 0
fi

disk=/dev/sdl
case "${1:-}" in
  '') ;;
  *) disk=$1 ;;
esac
case "$disk" in
  /dev/*) ;;
  *) disk=/dev/$disk ;;
esac
for part in "${disk}1" "${disk}3"; do
  if [ ! -b "$part" ]; then
    echo "mount.sh: $part is not a block device" >&2
    exit 1
  fi
done

mkdir -p "$base/sd-boot" "$base/sd-system" "$base/sd-vendor" "$base/sd-metadata" "$base/sd-data"
mountpoint -q "$base/sd-boot" || mount -o ro "${disk}1" "$base/sd-boot"
if [ -b "${disk}5" ]; then
  mountpoint -q "$base/sd-system" || mount -o ro "${disk}5" "$base/sd-system"
fi
if [ -b "${disk}6" ]; then
  mountpoint -q "$base/sd-vendor" || mount -o ro "${disk}6" "$base/sd-vendor"
fi
if [ -b "${disk}7" ]; then
  mountpoint -q "$base/sd-metadata" || mount -o ro "${disk}7" "$base/sd-metadata"
fi
mountpoint -q "$base/sd-data" || mount -o ro "${disk}3" "$base/sd-data"
