#!/usr/bin/env bash
set -euo pipefail

if (( $# > 1 )); then
    printf 'Usage: %s [disk-image]\n' "$0" >&2
    exit 2
fi

tests_dir=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
disk=${1:-$tests_dir/../build/disk.img}
if [[ ! -f $disk || ! -s $disk ]]; then
    printf 'No disk image at %s. Run ./build.sh first or pass a disk image.\n' "$disk" >&2
    exit 1
fi
disk=$(realpath -- "$disk")

if [[ ! -c /dev/kvm || ! -r /dev/kvm || ! -w /dev/kvm ]]; then
    printf 'This test requires read/write access to /dev/kvm.\n' >&2
    exit 1
fi
kvm_options=(--device /dev/kvm)
if (( EUID != 0 )) && [[ ! -O /dev/kvm && $(stat -c %a /dev/kvm) != *[67] ]]; then
    kvm_options+=(--group-add keep-groups)
fi

image=localhost/ubuntu-ovmf-test:latest
podman build -t "$image" -f "$tests_dir/Containerfile.ovmf" "$tests_dir"
exec podman run --rm --network none "${kvm_options[@]}" \
    --volume "$disk:/disk.img:ro,Z" \
    --env "BOOT_TIMEOUT=${BOOT_TIMEOUT:-120}" "$image"
