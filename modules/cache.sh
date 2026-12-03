# CACHE_MOUNTS lists the image paths currently mounted by cache_mount.
CACHE_MOUNTS=()

# cache_path normalizes an absolute path in the image and checks that it does
# not traverse a symlink in the image. An absolute symlink would otherwise be
# followed on the host and the bind mount would land on a host path.
# The normalized path is stored in CACHE_PATH.
# Usage: cache_path PATH
cache_path() {
  local comp
  local cur="${CHROOT_MOUNT}"
  local -a comps

  CACHE_PATH=""

  if [[ "${1}" != /* ]]; then
    echo -e "\033[0;31m### Error: CACHE path ${1} is not absolute.\033[0m"
    return 1
  fi

  IFS=/ read -r -a comps <<< "${1}"
  for comp in "${comps[@]}"; do
    case "${comp}" in
      "" | ".")
        continue
        ;;
      "..")
        echo -e "\033[0;31m### Error: CACHE path ${1} must not contain \"..\".\033[0m"
        return 1
        ;;
    esac

    CACHE_PATH="${CACHE_PATH}/${comp}"
    cur="${cur}/${comp}"

    if [[ -L "${cur}" ]]; then
      echo -e "\033[0;31m### Error: CACHE path ${CACHE_PATH} is a symlink in the image, use its target.\033[0m"
      return 1
    fi
    if [[ -e "${cur}" && ! -d "${cur}" ]]; then
      echo -e "\033[0;31m### Error: CACHE path ${CACHE_PATH} is not a directory in the image.\033[0m"
      return 1
    fi
  done

  if [[ -z "${CACHE_PATH}" ]]; then
    echo -e "\033[0;31m### Error: CACHE path must not be /.\033[0m"
    return 1
  fi
}

# cache_mount bind mounts ${PIMOD_CACHE}/mounts/PATH onto PATH in the image,
# so its content is kept across builds. A new cache directory gets the owner
# and mode of the image's directory.
# Usage: cache_mount PATH
cache_mount() {
  cache_path "${1}" || return 1
  local path="${CACHE_PATH}"
  local cache_dir
  local mounted

  for mounted in "${CACHE_MOUNTS[@]}"; do
    if [[ "${mounted}" == "${path}" ]]; then
      echo -e "\033[0;31m### Error: CACHE ${path} is already mounted.\033[0m"
      return 1
    fi
  done

  # PIMOD_CACHE may be relative, e.g., in the Docker image.
  cache_dir="$(realpath -m "${PIMOD_CACHE}")/mounts${path}"

  if [[ ! -d "${cache_dir}" ]]; then
    mkdir -p "${cache_dir}"
    if [[ -d "${CHROOT_MOUNT}${path}" ]]; then
      chown --reference="${CHROOT_MOUNT}${path}" "${cache_dir}"
      chmod --reference="${CHROOT_MOUNT}${path}" "${cache_dir}"
    fi
  fi

  mkdir -p "${CHROOT_MOUNT}${path}"
  mount --bind "${cache_dir}" "${CHROOT_MOUNT}${path}"

  CACHE_MOUNTS+=("${path}")
}

# cache_umount unmounts a cache mounted by cache_mount. The image's own
# content at PATH is visible again.
# Usage: cache_umount PATH
cache_umount() {
  cache_path "${1}" || return 1
  local path="${CACHE_PATH}"
  local mounted
  local -a remaining=()
  local found=0

  for mounted in "${CACHE_MOUNTS[@]}"; do
    if [[ "${mounted}" == "${path}" ]]; then
      found=1
    else
      remaining+=("${mounted}")
    fi
  done

  if [[ "${found}" -eq 0 ]]; then
    echo -e "\033[0;31m### Error: CACHE ${path} is not mounted.\033[0m"
    return 1
  fi

  umount "${CHROOT_MOUNT}${path}"

  CACHE_MOUNTS=("${remaining[@]}")
}

# cache_teardown unmounts all caches still mounted, the latest first, so
# nested caches are unmounted before their parents.
cache_teardown() {
  local i

  for ((i = ${#CACHE_MOUNTS[@]} - 1; i >= 0; i--)); do
    echo -e "\033[0;33m### Warning: CACHE ${CACHE_MOUNTS[i]} is still mounted, unmounting it.\033[0m"
    cache_umount "${CACHE_MOUNTS[i]}"
  done
}
