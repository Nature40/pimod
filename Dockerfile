FROM debian:trixie-slim

LABEL description="Reconfigure Raspberry Pi images with an easy, Docker-like configuration file"
LABEL maintainer="hoechst@trackit.systems"
LABEL version="0.12.0"

RUN bash

# Upgrade the base image's packages, as debian:trixie-slim is only refreshed
# every few weeks and would otherwise lack the latest security updates.
RUN apt-get update && \
  apt-get upgrade -y && \
  apt-get install -y \
  binfmt-support \
  bmaptool \
  curl \
  exfatprogs \
  e2fsprogs \
  fdisk \
  file \
  git \
  kpartx \
  lsof \
  p7zip-full \
  qemu-user-static \
  rsync \
  unzip \
  xz-utils \
  units

RUN mkdir /pimod
COPY . /pimod/

ENV PATH="/pimod:${PATH}"
ENV PIMOD_CACHE=".cache"

WORKDIR /pimod
CMD ["pimod.sh", "Pifile"]
