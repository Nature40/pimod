if [ -z "${PIMOD_CACHE+x}" ]; then
  PIMOD_CACHE="/var/cache/pimod"
fi

# from_remote_valid checks if the given string indicates a valid URL.
from_remote_valid() {
  local schemeRegexp="^(https?|ftp)://.*"
  [[ $1 =~ $schemeRegexp ]]
}

# from_remote_download downloads a URL to a path. The file is written to a
# temporary ".part" file first and only moved into place once complete, so an
# interrupted or failed download never leaves a truncated file in the cache.
# A download that receives no data for 60 seconds is aborted and, like other
# transient errors, retried.
# Usage: from_remote_download URL PATH
from_remote_download() {
  local url="${1}"
  local path="${2}"

  mkdir -p "$(dirname "${path}")"

  if ! curl --fail --location --retry 3 --connect-timeout 30 \
      --speed-limit 1 --speed-time 60 \
      --progress-bar -o "${path}.part" "${url}"; then
    rm -f "${path}.part"
    echo -e "\033[0;31m### Error: Downloading ${url} failed.\033[0m"
    return 1
  fi

  mv "${path}.part" "${path}"
}

# from_remote_cache downloads a URL into PIMOD_CACHE unless it is already
# cached. The cached file's path is stored in REMOTE_CACHE_PATH.
# Usage: from_remote_cache URL
from_remote_cache() {
  local url="${1}"
  REMOTE_CACHE_PATH="${PIMOD_CACHE}/$(echo "${url}" | sed 's/.*:\/\///')"

  if [ -f "${REMOTE_CACHE_PATH}" ]; then
    echo "Using cache: ${REMOTE_CACHE_PATH}"
  else
    echo "Fetching remote: ${url}"
    from_remote_download "${url}" "${REMOTE_CACHE_PATH}" || return 1
  fi
}

# apply_creation_mode sets a regular file to the mode a shell redirect would
# have used under the current umask. mktemp creates 0600, and writing into
# that existing file keeps 0600; mv and cp cannot add permission bits later.
apply_creation_mode() {
  local path="${1}"
  local mask
  mask=$(umask)
  chmod "$(printf '%o' $((0666 & ~mask)))" "${path}"
}

# unarchive_image extracts files from an image and moves the largest to a given path.
unarchive_image() {
  local archive="${1}"
  local tmpfile="${2}"
  local unzip_image
  unzip_dir=$(mktemp -d)

  7z e -bd -o"${unzip_dir}" "${archive}"

  # pick largest file, as it is most likely the image
  # shellcheck disable=SC2012
  unzip_image=$(ls -S -1 "${unzip_dir}" | head -n1)
  mv "${unzip_dir}/${unzip_image}" "${tmpfile}"
  rm -rf "${unzip_dir}"
}

# from_remote_fetch tries to fetch a remote image and uses it for FROM.
from_remote_fetch() {
  local download_path

  from_remote_cache "${1}" || return 1
  download_path="${REMOTE_CACHE_PATH}"

  local tmpfile
  local mime

  tmpfile=$(mktemp -u)
  mime=$(file -b --mime-type "${download_path}")

  case "${mime}" in
    application/octet-stream)
      # let's seriously hope it's an image..
      cp "${download_path}" "${tmpfile}"
      ;;

    application/zip)
      unarchive_image "${download_path}" "${tmpfile}"
      ;;

    application/x-7z-compressed)
      unarchive_image "${download_path}" "${tmpfile}"
      ;;

    application/gzip | application/x-gzip)
      # Decompress and check if it's a tarball
      local decompressed
      decompressed=$(mktemp)
      gunzip -c "${download_path}" > "${decompressed}"

      local decompressed_mime
      decompressed_mime=$(file -b --mime-type "${decompressed}")

      if [[ "${decompressed_mime}" == "application/x-tar" ]]; then
        # It's a .tar.gz, extract the tarball
        unarchive_image "${decompressed}" "${tmpfile}"
        rm "${decompressed}"
      else
        # Just a gzipped image
        mv "${decompressed}" "${tmpfile}"
      fi
      ;;

    application/x-xz)
      # Decompress and check if it's a tarball
      local decompressed
      decompressed=$(mktemp)
      unxz -c "${download_path}" > "${decompressed}"

      local decompressed_mime
      decompressed_mime=$(file -b --mime-type "${decompressed}")

      if [[ "${decompressed_mime}" == "application/x-tar" ]]; then
        # It's a .tar.xz, extract the tarball
        unarchive_image "${decompressed}" "${tmpfile}"
        rm "${decompressed}"
      else
        # Just an xz compressed image
        mv "${decompressed}" "${tmpfile}"
      fi
      ;;

    application/x-tar)
      # Plain tarball
      unarchive_image "${download_path}" "${tmpfile}"
      ;;

    *)
      echo -e "\033[0;31m### Error: Unknown MIME ${mime}\033[0m"
      return 1
      ;;
  esac

  apply_creation_mode "${tmpfile}"

  export SOURCE_IMG="${tmpfile}"
  export SOURCE_IMG_TMP=1
}
