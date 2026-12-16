# PIMOD_BMAP enables creating a block map (bmap) of the final image, set by
# pimod's --bmap option.
if [ -z "${PIMOD_BMAP+x}" ]; then
  PIMOD_BMAP=0
fi

# PIMOD_ZERO is set by ZERO, so that bmap_create can hint at it otherwise.
PIMOD_ZERO=0

# bmap_check fails if a block map cannot be created for the given destination.
# It runs before the image is written, so a build does not fail at its end.
# Usage: bmap_check DEST_IMG
bmap_check() {
  if [[ -b "${1}" ]]; then
    echo -e "\033[0;31m### Error: No bmap can be created for block device ${1}.\033[0m"
    return 1
  fi
}

# bmap_create writes a block map of the given image to IMAGE.bmap. Runs of
# zeros are deallocated first, as bmaptool only leaves out holes in the image
# file. This changes the file's allocation on disk, but not its content.
# Usage: bmap_create IMAGE
bmap_create() {
  local img="${1}"

  echo -e "\033[0;32m### BMAP ${1}.bmap\033[0m"

  if [ "${PIMOD_ZERO}" -eq 0 ]; then
    echo -e "\033[0;36m### Hint: Use ZERO, so that unused space in the root filesystem is left out of the bmap.\033[0m"
  fi

  if ! fallocate --dig-holes "${img}"; then
    echo -e "\033[0;31m### Error: Could not deallocate zeros in ${1}; the filesystem may not support holes.\033[0m"
    return 1
  fi

  if ! bmaptool create -o "${img}.bmap" "${img}"; then
    echo -e "\033[0;31m### Error: bmaptool could not create ${1}.bmap; the filesystem may not report holes (e.g., Docker Desktop's file sharing).\033[0m"
    return 1
  fi

  local mapped size
  mapped=$(sed -n 's/.*<MappedBlocksCount> *\([0-9]*\) *<.*/\1/p' "${img}.bmap")
  size=$(sed -n 's/.*<BlocksCount> *\([0-9]*\) *<.*/\1/p' "${img}.bmap")
  echo "Mapped ${mapped} of ${size} blocks"
}
