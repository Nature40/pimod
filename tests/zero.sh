#!/usr/bin/env bash
# Runs ZERO and SHRINK on generated test images and validates that free space
# holds zeros and, where discard is possible, takes up no disk space. The
# fallback to filling free space with zeros is tested with a failing fstrim.
# Requires root and kpartx.
#
# Usage: sudo tests/zero.sh

set -euo pipefail

root_dir="$(cd -P "$(dirname "${BASH_SOURCE[0]}")/.." >/dev/null && pwd)"
pimod="${root_dir}/pimod.sh"
work=$(mktemp -d)
loops=()
cleanup() {
  for loop in "${loops[@]}"; do losetup -d "${loop}" || true; done
  rm -rf "${work}"
}
trap cleanup EXIT
cd "${work}"

MiB=$((1024 * 1024))

# allocated FILE prints the disk space FILE takes up in bytes.
allocated() {
  echo $(( $(stat -c '%b * %B' "${1}") ))
}

# compressed FILE prints the size of FILE compressed with gzip in bytes.
compressed() {
  gzip -1 -c "${1}" | wc -c
}

# check_zeroed IMAGE fails if the free space of IMAGE does not hold zeros: the
# image only holds 20 MiB of random data then, which do not compress.
check_zeroed() {
  local size
  size=$(compressed "${1}")
  echo "${1}: $((size / MiB)) MiB compressed"
  [[ "${size}" -lt $((40 * MiB)) ]]
}

# check_sparse IMAGE fails if the free space of IMAGE takes up disk space.
check_sparse() {
  local size
  size=$(allocated "${1}")
  echo "${1}: $((size / MiB)) MiB allocated"
  [[ "${size}" -lt $((40 * MiB)) ]]
}

# no_notice LOG fails if LOG shows that free space could not be discarded.
no_notice() {
  if grep -q "Free space cannot be discarded" "${1}"; then
    echo "### Error: Free space was not discarded"
    exit 1
  fi
}

# Source image: a 16 MiB first partition and an ext4 root file system with
# 20 MiB of data. Another 100 MiB were written and deleted, so the free space
# holds leftover data, which only ZERO turns into zeros.
truncate -s 256M src.img
printf 'label: dos\n,16M\n,,83\n' | sfdisk -q src.img

loop=$(losetup -f --show src.img)
kpartx -as "${loop}"
root="/dev/mapper/$(basename "${loop}")p2"
mkfs.ext4 -q "${root}"
mkdir rootfs
mount "${root}" rootfs
mkdir rootfs/etc rootfs/dev rootfs/sys rootfs/proc
touch rootfs/etc/resolv.conf
head -c 20M /dev/urandom > rootfs/data
head -c 100M /dev/urandom > rootfs/deleted
sync
rm rootfs/deleted
umount rootfs
kpartx -ds "${loop}"
losetup -d "${loop}"

# A failing fstrim, as on hosts without discard support.
mkdir bin
printf '#!/bin/sh\necho "fstrim: discard not supported" >&2\nexit 1\n' > bin/fstrim
chmod +x bin/fstrim

echo "### The copy of the source image is sparse"
printf 'FROM src.img 2\nTO plain.img\n' > Plain.Pifile
"${pimod}" Plain.Pifile
size=$(allocated plain.img)
echo "plain.img: $((size / MiB)) MiB allocated"
# The leftover data is kept, but the never written space is not allocated.
[[ "${size}" -gt $((100 * MiB)) && "${size}" -lt $((200 * MiB)) ]]

echo "### ZERO discards free space"
printf 'FROM src.img 2\nTO zero.img\nZERO\n' > Zero.Pifile
"${pimod}" Zero.Pifile | tee zero.log
no_notice zero.log
check_zeroed zero.img
check_sparse zero.img

echo "### ZERO falls back to filling free space with zeros"
printf 'FROM src.img 2\nTO fill.img\nZERO\n' > Fill.Pifile
PATH="${work}/bin:${PATH}" "${pimod}" Fill.Pifile | tee fill.log
grep -q "filling it with zeros instead" fill.log
check_zeroed fill.img

echo "### ZERO fills free space with zeros on block devices"
truncate -s 256M device.img
loop=$(losetup -f --show device.img)
loops+=("${loop}")
printf 'FROM src.img 2\nTO %s\nZERO\n' "${loop}" > Device.Pifile
"${pimod}" Device.Pifile | tee device.log
grep -q "filling it with zeros instead" device.log
check_zeroed device.img

echo "### SHRINK after ZERO discards free space"
printf 'FROM src.img 2\nTO shrink.img\nZERO\nSHRINK\n' > Shrink.Pifile
"${pimod}" Shrink.Pifile | tee shrink.log
no_notice shrink.log
check_zeroed shrink.img
check_sparse shrink.img

echo "### SHRINK after ZERO falls back to filling free space with zeros"
printf 'FROM src.img 2\nTO shrinkfill.img\nZERO\nSHRINK\n' > ShrinkFill.Pifile
PATH="${work}/bin:${PATH}" "${pimod}" ShrinkFill.Pifile | tee shrinkfill.log
[[ "$(grep -c "filling it with zeros instead" shrinkfill.log)" -eq 2 ]]
check_zeroed shrinkfill.img

echo "### SHRINK without ZERO does not fill free space with zeros"
printf 'FROM src.img 2\nTO shrinkonly.img\nSHRINK\n' > ShrinkOnly.Pifile
PATH="${work}/bin:${PATH}" "${pimod}" ShrinkOnly.Pifile | tee shrinkonly.log
grep -q "Free space cannot be discarded" shrinkonly.log
if grep -q "filling it with zeros instead" shrinkonly.log; then
  echo "### Error: SHRINK filled free space with zeros without ZERO"
  exit 1
fi

for img in zero.img fill.img shrink.img shrinkfill.img; do
  loop=$(losetup -f --show "${img}")
  kpartx -as "${loop}"
  e2fsck -fn "/dev/mapper/$(basename "${loop}")p2"
  kpartx -ds "${loop}"
  losetup -d "${loop}"
done

echo "### zero tests passed"
