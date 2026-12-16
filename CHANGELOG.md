# Changelog
All notable changes to this project will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.0.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## How to draft a release?
1. Update this `CHANGELOG.md` file:
    1. Add a new headline for the next release version below _Unreleased_.
    2. Add a link for the next release similar to the others to the bottom and update the _Unreleased_ URL.
2. Update the `version` within the `Dockerfile`.
3. Create a commit for the release.
4. Create a (signed) git tag in the form of `vX.Y.Z`, e.g., `v0.1.0` or `v1.2.3`.
5. Push both the commit and the tag.
6. The `release` workflow builds and pushes the Docker image `nature40/pimod:vX.Y.Z`, generates its SBOMs and creates the GitHub release for the pushed tag with the SBOMs attached.
   The title is `${VERSION} - ${YYYY-MM-DD}` and the description is the section from this `CHANGELOG.md`, both taken from the `## [X.Y.Z] - YYYY-MM-DD` headline.

## [Unreleased]

## [0.12.1] - 2026-12-16
### Fixed
- The Docker image includes the latest Debian security updates, also for packages of the base image.
- The nightly scan of the Docker images rebuilds them again. A release image that could not be scanned made the scan fail before, which skipped the rebuilds.

## [0.12.0] - 2026-12-16
### Added
- The Docker Hub overview is maintained in `DOCKERHUB.md` and updated on every push to master.
- Docker images are also published to GitHub Container Registry as `ghcr.io/nature40/pimod`, with the same tags as on Docker Hub.
- `--bmap` (and the action's `bmap` input) creates a block map of the image as `IMAGE.bmap`, so that `bmaptool` and other flashing tools only write blocks that hold data. The image's content does not change. `bmaptool` is included in the Docker image.

### Changed
- `ZERO` discards free space with `fstrim` instead of filling it with zeros, which is much faster and leaves holes in the image file. It falls back to filling with zeros if discard is not supported, e.g., for block devices or on Docker Desktop's file sharing.
- `SHRINK` discards free space after resizing the filesystem, so blocks moved by `resize2fs` do not leave data behind.
- Copied images keep their holes and take up less disk space.

## [0.11.0] - 2026-12-03
### Added
- `FROM`, `INCLUDE` and `INSTALL` accept `s3://BUCKET/KEY` URLs. They are signed with the standard `AWS_*` environment variables and downloaded with curl, so no S3 client is needed.
- Releases come with an SPDX SBOM for each platform of the Docker image.
- The Docker images `latest` and the newest release are scanned daily and rebuilt when a fix for a high or critical vulnerability is available.

### Changed
- Docker images are always built from the current base image, without build cache, so they include the latest Debian security updates.
- GitHub Actions are updated by Dependabot instead of Renovate.

## [0.10.0] - 2026-12-03
### Added
- `INSTALL` accepts a URL as source. The file is downloaded on the host and cached in `PIMOD_CACHE`, like `FROM` images and `INCLUDE` Pifiles.
- `CACHE` and `UNCACHE` keep directories in the image, such as package manager caches, in `PIMOD_CACHE` across builds.
- VS Code extension 0.1.2: highlights `CACHE` and `UNCACHE`.

### Changed
- Downloads use curl instead of wget. Hosts running pimod outside the Docker image or the GitHub Action need `curl` installed.

## [0.9.5] - 2026-12-03
### Added
- Tests for `SHRINK` on MBR and GPT images (`tests/shrink.sh`) and for creating and applying pidiff updates (`tests/pidiff.sh`), run in CI.
- VS Code extension 0.1.1: files named `Pifile` are recognized as Pifiles.

### Changed
- Errors after the chroot teardown, e.g. in `SHRINK`, now fail the build. Previously they were ignored and pimod exited with 0.
- `ENV` values are no longer expanded within the image: `ENV P '/opt/bin:$PATH'` now sets the literal string `/opt/bin:$PATH`. Use double quotes to expand a value on the host when the Pifile is read.
- The host's binfmt handlers enabled for QEMU are left enabled on teardown, as they are host-wide.
- pidiff transfers ACLs and extended attributes (`--acls --xattrs`), e.g. file capabilities.
- The Docker image is published as `latest` only from `master`; version tags publish their version tag, and pull requests only build the image.
- ShellCheck checks all scripts.

### Fixed
- `SHRINK` keeps GPT images valid: the backup GPT header and partition table are rewritten at the new end of the image.
- `SHRINK` stops when the file system check fails, and reports the real `resize2fs` and `sfdisk` exit codes.
- `ENV` values are quoted, so values with spaces, quotes, `$` or `;` reach `RUN` and `HOST` unchanged.
- `@@VAR@@` is substituted at every occurrence, and values containing `&` or `'` are substituted correctly.
- `ADDPART` formats the partition it created; a second `ADDPART` no longer reformats the first one.
- Interrupted downloads of remote images and Pifiles no longer leave a truncated file in the cache.
- `RUN` fails when the `WORKDIR` does not exist instead of running in `/`.
- Errors during a partially completed chroot setup are cleaned up properly and keep their exit code.
- `/etc/ld.so.preload` is restored on hosts without QEMU, e.g. native ARM hosts.
- pidiff:
  - The generated `batch.sh` works with newer rsync versions, which quote the command. Previously it applied nothing and still reported success.
  - The generated `batch.sh` reports rsync errors, and quotes the batch file name.
  - The pidiff GitHub Action no longer interpolates its inputs into the shell script.

## [0.9.4] - 2026-11-13
### Added
- GitHub Action: `environment` input to pass environment variables to the Pifile, like the list form of docker compose's `environment`: `NAME` forwards a variable from the step's environment (multi-line values work), `NAME=value` sets it. Previously no variables reached the Pifile, as the action runs pimod via `sudo`.

### Changed
- GitHub Action: the `pifile` input is passed to `pimod.sh` as a single, quoted argument.

## [0.9.3] - 2026-09-23
### Fixed
- Remote images decompressed from gzip or xz, and images extracted from archives, are given the mode a shell redirect would use under the current umask (`0666 & ~umask`).
  - `mktemp` creates the temporary file as mode 600, and the later move keeps that mode, so a root-owned image was unreadable by other users (for example the GitHub Actions `runner` user zipping the result).
  - Root's default umask `022` again yields mode 644, matching pimod 0.9.1. A private umask such as `077` still yields mode 600.

## [0.9.2] - 2026-09-17
### Added
- `FROM` with a remote URL now supports compressed tarballs (`.tar.gz`, `.tar.xz`) and plain tarballs (`.tar`) in addition to bare compressed images.
  - Gzip/xz payloads are inspected after decompression: if the result is a tarball it is extracted, otherwise it is used directly as the image (preserving the previous behaviour for `.img.gz`/`.img.xz`).
- pidiff GitHub Action now accepts additional `rsync_options`.

### Changed
- Documented the finalize stage, host install packages, GitHub Action usage, and Docker Compose service name in the README.
- Updated GitHub Actions: docker/setup-buildx-action v4, docker/build-push-action v7, docker/metadata-action v6, docker/login-action v4, docker/setup-qemu-action v4, and actions/checkout v7.
- Switched Renovate preset from `config:base` to `config:recommended`.

### Fixed
- Default `--resolv` handling now checks `PIMOD_HOST_RESOLV_TYPE` instead of the unused `PIMOD_HOST_RESOLV`, so an env-set type is no longer overwritten back to `auto` when the module is sourced.
- `pimod.sh` now locates modules, stages, and the Pifile from the real script directory (`BASH_SOURCE`, following symlinks) instead of `$(dirname "$0")` and relative `pushd`.
  - Invoking pimod through a symlink or from a working directory other than the repo root no longer fails to source those files.

## [0.9.1] - 2024-12-22
### Fixed
- **Critical**: Fixed ext4 filesystem corruption in `SHRINK` command caused by resizing mounted filesystems.
  - The filesystem is now properly unmounted before resize operations.
  - Moved `SHRINK` to new stage 50-finalize that runs after chroot teardown for cleaner separation.

### Changed
- Improved code architecture by introducing stage 50-finalize for image-level operations.
  - Stage 40-postprocess now only handles operations requiring active chroot (PUMP, ZERO).
  - Stage 50-finalize handles operations on unmounted images (SHRINK).

## [0.9.0] - 2025-12-19
### Added
- New `SHRINK` command to optimize image size by shrinking the filesystem and partition.
  - Automatically shrinks to minimum size plus 5% safety buffer.
  - Optionally accepts target size parameter (e.g., `SHRINK 2G`) with K, M, G suffixes.
- New `pidiff.sh` tool for generating rsync-based incremental updates between disk images.
  - Includes metadata injection, version tracking, and GitHub Action support.

### Changed
- Enhanced `INCLUDE` command to support remote Pifiles from URLs (e.g., GitHub) with automatic caching support.

## [0.8.0] - 2025-10-22
### Added
- New `ZERO` command to fill unused filesystem space with zeros for better image compression.

### Changed
- Updated Docker base image from debian:bookworm-slim to debian:trixie-slim.

## [0.7.0] - 2025-01-07
### Added
- New `ADDPART` command to add partitions of a given size, partition type and file system to the image.

### Changed
- Updated CI badges.
- Updated actions/checkout action to v5.

## [0.6.1] - 2024-07-08
### Added
- Building Docker images for linux/arm/v7.
- Configure Renovate for automated updates.
- Installed git in docker container to support git-based versioning

### Changed
- Reworked the README to ease readability and understanding of pimod's internals.

## [0.6.0] - 2022-02-12
### Added
- New -r/--resolv flag to select which /etc/resolv.conf to use.

### Fixed
- Apply `ENV` variables also to `HOST` commands.

## [0.5.0] - 2022-01-17
### Added
- New `ENV` command for environment variables.
- New `EXTRACT` command to copy files back to the host; @sensslen.

## [0.4.4] - 2021-11-09
### Added
- Bind /sys, allow the usage of docker inside pimod

## [0.4.3] - 2021-11-09
### Fixed
- PARTUUIDs got rewritten by parted - replaced by sfdisk

## [0.4.2] - 2021-11-04
### Fixed
- Limitedness of PUMP command

## [0.4.1] - 2021-11-02
### Fixed
- Shell-escaped RUN command strings by esceval

## [0.4.0] - 2021-10-07
### Added
- WORKDIR command to specify the working directory within the image.

### Fixed
- Brought latest version of pimod back to GitHub Marketplace.

## [0.3.1] - 2021-10-04
### Added
- pimod.sh -t: trace executed commands for debugging.
- Started a CHANGELOG.md with prior changes.

### Changed
- FROM: document PARTITION_NO argument.

### Fixed
- PUMP: fix behavior for bigger partition tables.
- Print Warning on QEMU binary fmt loading err.

## [0.3.0] - 2021-09-23
### Added
- Adjust GitHub Actions for Pull Requests.
- Add INCLUDE command; @aniongithub.

## [0.2.2] - 2021-05-02
### Changed
- Printing file system usage information, if PUMP was used.
- Warn for Windows/DOS newlines.

### Fixed
- qemu_setup: determine path by command -v
- from_remote_fetch: delete image if download failed.

## [0.2.1] - 2021-01-17
### Fixed
- Changed GitHub Action name for marketplace submission.
- Successful e2fsck lead to failing build.

## [0.2] - 2020-12-01
### Added
- Introducing shellcheck CI integration.
- Added paper to readme, <https://jonashoechst.de/assets/papers/hoechst2020pimod.pdf>.
- Implemented reusable GitHub Action.

### Changed
- Basing Docker container on debian:bullseye-slim.

### Fixed
- Disable bash error abort in file name parsing.
- Fixed a bug, where killing of remaining processes failed.
- Adjusted Dockerfile to reflect project structure.

## [0.1] - 2020-04-26
### Added
- Initial release of a working version of pimod.

[Unreleased]: https://github.com/Nature40/pimod/compare/v0.12.1...HEAD
[0.12.1]: https://github.com/Nature40/pimod/compare/v0.12.0...v0.12.1
[0.12.0]: https://github.com/Nature40/pimod/compare/v0.11.0...v0.12.0
[0.11.0]: https://github.com/Nature40/pimod/compare/v0.10.0...v0.11.0
[0.10.0]: https://github.com/Nature40/pimod/compare/v0.9.5...v0.10.0
[0.9.5]: https://github.com/Nature40/pimod/compare/v0.9.4...v0.9.5
[0.9.4]: https://github.com/Nature40/pimod/compare/v0.9.3...v0.9.4
[0.9.3]: https://github.com/Nature40/pimod/compare/v0.9.2...v0.9.3
[0.9.2]: https://github.com/Nature40/pimod/compare/v0.9.1...v0.9.2
[0.9.1]: https://github.com/Nature40/pimod/compare/v0.9.0...v0.9.1
[0.9.0]: https://github.com/Nature40/pimod/compare/v0.8.0...v0.9.0
[0.8.0]: https://github.com/Nature40/pimod/compare/v0.7.0...v0.8.0
[0.7.0]: https://github.com/Nature40/pimod/compare/v0.6.1...v0.7.0
[0.6.1]: https://github.com/Nature40/pimod/compare/v0.6.0...v0.6.1
[0.6.0]: https://github.com/Nature40/pimod/compare/v0.5.0...v0.6.0
[0.5.0]: https://github.com/Nature40/pimod/compare/v0.4.4...v0.5.0
[0.4.4]: https://github.com/Nature40/pimod/compare/v0.4.3...v0.4.4
[0.4.3]: https://github.com/Nature40/pimod/compare/v0.4.2...v0.4.3
[0.4.2]: https://github.com/Nature40/pimod/compare/v0.4.1...v0.4.2
[0.4.1]: https://github.com/Nature40/pimod/compare/v0.4.0...v0.4.1
[0.4.0]: https://github.com/Nature40/pimod/compare/v0.3.1...v0.4.0
[0.3.1]: https://github.com/Nature40/pimod/compare/v0.3.0...v0.3.1
[0.3.0]: https://github.com/Nature40/pimod/compare/v0.2.2...v0.3.0
[0.2.2]: https://github.com/Nature40/pimod/compare/v0.2.1...v0.2.2
[0.2.1]: https://github.com/Nature40/pimod/compare/v0.2...v0.2.1
[0.2]: https://github.com/Nature40/pimod/compare/v0.1...v0.2
[0.1]: https://github.com/Nature40/pimod/releases/tag/v0.1
