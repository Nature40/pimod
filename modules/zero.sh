# PIMOD_ZERO is set by ZERO, so that SHRINK knows whether free space has to be
# zeroed and bmap_create can hint at ZERO otherwise.
# shellcheck disable=SC2034  # set by ZERO, read by SHRINK and bmap_create
PIMOD_ZERO=0

# zero_trim discards the free blocks of the filesystem mounted at the given
# directory. For a filesystem in an image file, the loop device turns the
# discards into holes in the file: free space then reads as zeros and takes up
# no disk space. On other devices, e.g., SD cards, discarded blocks do not
# necessarily read as zeros, so zero_trim fails for them. It also fails if
# discard is not supported, e.g., for images on Docker Desktop's file sharing.
# Usage: zero_trim DIR
zero_trim() {
  if [[ ! -f "${DEST_IMG}" ]]; then
    return 1
  fi

  fstrim -v "${1}"
}

# zero_fill fills the free space of the filesystem mounted at the given
# directory with zeros, by writing a file of zeros until the filesystem is
# full and deleting it again. This works everywhere, but writes the whole free
# space and keeps it allocated in the image file.
# Usage: zero_fill DIR
zero_fill() {
  local zero_file="${1}/zero.fill"

  dd if=/dev/zero of="${zero_file}" bs=1M status=progress || true
  rm "${zero_file}"
}
