#!/usr/bin/env bash

set -eu

project_dir=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)

suite=resolute
distro=ubuntu
arch=amd64
snapshot_time=2026-12-04T12:00:00Z
root_size=${ROOTFS_SIZE:-1G}

snapshot=$(date -u -d "$snapshot_time" +%Y%m%dT%H%M%SZ)
SOURCE_DATE_EPOCH=$(date -u -d "$snapshot_time" +%s)
mirror="https://snapshot.ubuntu.com/ubuntu/$snapshot/"
keyring=/usr/share/keyrings/ubuntu-archive-keyring.gpg
tarball=${distro}-${suite}-${arch}-${snapshot}.tar
root_uuid=4e3a9cc6-cbe4-4dcb-ae45-34741e3d6412
esp_partuuid=730c9041-56fd-4a2d-b7ba-5b63fe5d6e0a

echo "Building workbench.."
podman build -t localhost/ubuntu-builder:latest -f "$project_dir/Containerfile" "$project_dir"

mkdir -p build/apt-cache
staging_dir=$(mktemp -d build/.disk-build.XXXXXXXX)
trap 'rm -rf -- "$staging_dir"' EXIT
staging_path=${staging_dir#build/}

BUILDER=(
  podman run --rm --name build-ubuntu
  -v "$PWD/build:/work:Z"
  -v "$project_dir/boot:/boot-hooks:ro,Z"
  -w /work
  --env "SOURCE_DATE_EPOCH=${SOURCE_DATE_EPOCH}"
  --env "E2FSPROGS_FAKE_TIME=${SOURCE_DATE_EPOCH}"
  localhost/ubuntu-builder:latest
)

echo "Building rootfs"
"${BUILDER[@]}" mmdebstrap \
  --skip=essential/unlink \
  --setup-hook='mkdir -p "$1/var/cache/apt/archives"' \
  --setup-hook='sync-in /work/apt-cache /var/cache/apt/archives/' \
  --setup-hook='install -D -m 0644 /boot-hooks/dracut.conf "$1/etc/dracut.conf.d/90-image.conf"' \
  --customize-hook='sync-out /var/cache/apt/archives /work/apt-cache' \
  --architectures=amd64 \
  --variant=apt \
  --include=ca-certificates,ubuntu-keyring,openssh-server,systemd-sysv,linux-image-virtual,dracut,systemd-ukify,systemd-boot-efi \
  --customize-hook='printf "%s\n" ubuntu > "$1/etc/hostname"' \
  --customize-hook='install -D -m 0755 /boot-hooks/zz-ukify "$1/etc/kernel/postinst.d/zz-ukify"' \
  --customize-hook='rm -f -- "$1"/etc/ssh/ssh_host_*_key "$1"/etc/ssh/ssh_host_*_key.pub' \
  --customize-hook="sh /boot-hooks/build-uki \"\$1\" $root_uuid $esp_partuuid" \
  --customize-hook="download /tmp/BOOTX64.EFI /work/$staging_path/BOOTX64.EFI" \
  "$suite" "$staging_path/$tarball" \
  "deb [signed-by=$keyring] $mirror $suite main universe" \
  "deb [signed-by=$keyring] $mirror $suite-updates main universe" \
  "deb [signed-by=$keyring] $mirror $suite-security main universe"

echo "Building ext4 filesystem"
"${BUILDER[@]}" env LC_ALL=C.UTF-8 mke2fs -t ext4 -b 4096 -U "$root_uuid" \
  -E "hash_seed=$root_uuid,lazy_itable_init=0,lazy_journal_init=0" \
  -d "$staging_path/$tarball" "$staging_path/rootfs.ext4" "$root_size"

echo "Building disk image"
"${BUILDER[@]}" sh /boot-hooks/build-disk "$staging_path" "$esp_partuuid"
mv -- "$staging_dir/$tarball" "$staging_dir/rootfs.ext4" "$staging_dir/disk.img" build/
