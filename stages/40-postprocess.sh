post_stage() {
  resolv_conf_teardown

  chroot_teardown "${DEST_IMG}"
}

# PUMP increases the image's size about the given amount.
#
# Usage: PUMP SIZE_IN_MB
PUMP() {
  echo -e "\033[0;32m### PUMP ${1}; file system usage:\033[0m"
  df -h "${CHROOT_MOUNT}"
}

# ZERO zeroes the free space of the root filesystem. Free blocks are discarded,
# which leaves holes in the image file. If that is not possible, the free space
# is filled with zeros instead.
#
# Usage: ZERO
ZERO() {
  echo -e "\033[0;32m### ZERO\033[0m"
  if ! zero_trim "${CHROOT_MOUNT}"; then
    echo -e "\033[0;36m### Notice: Free space cannot be discarded, filling it with zeros instead.\033[0m"
    zero_fill "${CHROOT_MOUNT}"
  fi
  # PIMOD_ZERO is defined in modules/zero.sh
  # shellcheck disable=SC2034  # read by SHRINK and bmap_create
  PIMOD_ZERO=1
}
