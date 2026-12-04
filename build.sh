#!/usr/bin/env bash

set -eu

suite=resolute
distro=ubuntu
arch=amd64

snapshot_time=2026-12-04T12:00:00Z
snapshot=$(date -u -d "$snapshot_time" +%Y%m%dT%H%M%SZ)
SOURCE_DATE_EPOCH=$(date -u -d "$snapshot_time" +%s)
mirror="https://snapshot.ubuntu.com/ubuntu/$snapshot/"
keyring=/usr/share/keyrings/ubuntu-archive-keyring.gpg
tarball=${distro}-${suite}-${arch}-${snapshot}.tar

mkdir -p build/apt-cache

BUILDER=(
  podman run --rm --name build-ubuntu
  -v "$PWD/build:/work:Z"
  -w /work
  --env "SOURCE_DATE_EPOCH=${SOURCE_DATE_EPOCH}"
  --env "E2FSPROGS_FAKE_TIME=${SOURCE_DATE_EPOCH}"
  localhost/ubuntu-builder:latest
)

"${BUILDER[@]}" mmdebstrap \
  --skip=essential/unlink \
  --setup-hook='mkdir -p "$1/var/cache/apt/archives"' \
  --setup-hook='sync-in /work/apt-cache /var/cache/apt/archives/' \
  --customize-hook='sync-out /var/cache/apt/archives /work/apt-cache' \
  --architectures=amd64 \
  --variant=apt \
  --include=ca-certificates,ubuntu-keyring \
  --customize-hook='printf "%s\n" ubuntu > "$1/etc/hostname"' \
  "$suite" "${tarball}" \
  "deb [signed-by=$keyring] $mirror $suite main" \
  "deb [signed-by=$keyring] $mirror $suite-updates main" \
  "deb [signed-by=$keyring] $mirror $suite-security main"


uuid=4e3a9cc6-cbe4-4dcb-ae45-34741e3d6412

"${BUILDER[@]}" env LC_ALL=C.UTF-8 mke2fs -t ext4 -b 4096 -U "$uuid" \
  -E "hash_seed=$uuid,lazy_itable_init=0,lazy_journal_init=0" \
  -d "$tarball" rootfs.ext4 256M
