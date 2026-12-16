#!/usr/bin/env bash
# Creates block maps (bmaps) of generated test images with --bmap and validates
# them: the image content is unchanged, the map matches the image, ZERO leaves
# free space unmapped, and flashing with the map yields the image.
# Requires root, kpartx and bmaptool.
#
# Usage: sudo tests/bmap.sh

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

# bmap_value BMAP TAG prints the value of TAG in BMAP.
bmap_value() {
  sed -n "s/.*<${2}> *\([0-9]*\) *<.*/\1/p" "${1}"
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

echo "### bmap_create does not change the image content"
. "${root_dir}/modules/bmap.sh"
cp src.img direct.img
before=$(sha256sum < direct.img)
bmap_create direct.img
after=$(sha256sum < direct.img)
[[ "${before}" == "${after}" ]]
test -f direct.img.bmap

echo "### --bmap without ZERO"
printf 'FROM src.img 2\nTO plain.img\n' > Plain.Pifile
"${pimod}" --bmap Plain.Pifile | tee plain.log
grep -q "Hint: Use ZERO" plain.log
test -f plain.img.bmap
[[ "$(bmap_value plain.img.bmap ImageSize)" -eq "$(stat -c %s plain.img)" ]]

echo "### --bmap with ZERO"
printf 'FROM src.img 2\nTO zero.img\nZERO\n' > Zero.Pifile
"${pimod}" --bmap Zero.Pifile | tee zero.log
if grep -q "Hint: Use ZERO" zero.log; then
  echo "### Error: Hint at ZERO although ZERO was used"
  exit 1
fi
[[ "$(bmap_value zero.img.bmap ImageSize)" -eq "$(stat -c %s zero.img)" ]]

plain_mapped=$(bmap_value plain.img.bmap MappedBlocksCount)
zero_mapped=$(bmap_value zero.img.bmap MappedBlocksCount)
blocks=$(bmap_value zero.img.bmap BlocksCount)
block_size=$(bmap_value zero.img.bmap BlockSize)
echo "Mapped blocks: ${plain_mapped} without ZERO, ${zero_mapped} with ZERO, of ${blocks}"
# The deleted 100 MiB are mapped without ZERO, but not with it.
[[ $(( (plain_mapped - zero_mapped) * block_size )) -gt $(( 90 * 1024 * 1024 )) ]]

echo "### Flashing with the bmap yields the image"
# Unmapped blocks are holes in the image, which read as zeros. Flashing onto
# an empty (all-zero) target must therefore result in an identical copy.
truncate -s "$(stat -c %s zero.img)" flashed.img
bmaptool copy --bmap zero.img.bmap zero.img flashed.img
cmp zero.img flashed.img

echo "### --bmap fails for block devices before writing"
truncate -s 256M device.img
loop=$(losetup -f --show device.img)
loops+=("${loop}")
printf 'FROM src.img 2\nTO %s\n' "${loop}" > Device.Pifile
if "${pimod}" --bmap Device.Pifile > device.log 2>&1; then
  cat device.log
  echo "### Error: --bmap with a block device did not fail"
  exit 1
fi
grep -q "No bmap can be created for block device" device.log
if grep -q "Writing src.img to block device" device.log; then
  echo "### Error: The block device was written before failing"
  exit 1
fi

echo "### bmap tests passed"
