#!/usr/bin/env bash
set -euo pipefail
shopt -s nullglob

if (( $# > 1 )); then
    printf 'Usage: %s [second-disk-output]\n' "$0" >&2
    exit 2
fi
disk_output=
if (( $# == 1 )); then
    disk_output=$(realpath -m -- "$1")
fi

project_dir=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
test_dir=$(mktemp -d)

remove_tree() {
    # Cached files created in the builder can be owned by subordinate UIDs.
    rm -rf -- "$1" 2>/dev/null || podman unshare rm -rf -- "$1"
}
trap 'remove_tree "$test_dir"' EXIT

hash_build() {
    local tarballs=(build/*.tar)
    if (( ${#tarballs[@]} != 1 )); then
        printf 'Expected one root filesystem tarball, found %s\n' "${#tarballs[@]}" >&2
        return 1
    fi
    sha256sum -- "${tarballs[0]}" build/rootfs.ext4 build/disk.img
}

cp -R -- "$project_dir/boot" "$test_dir/boot"
cd -- "$test_dir"

printf '\nFirst clean build\n'
"$project_dir/build.sh"
hash_build > first.sha256
cat first.sha256

remove_tree "$test_dir/build"

printf '\nSecond clean build\n'
"$project_dir/build.sh"
hash_build > second.sha256
cat second.sha256
if [[ -n $disk_output ]]; then
    mv -T -- build/disk.img "$disk_output"
fi

printf '\nComparing SHA-256 hashes\n'
if diff -u first.sha256 second.sha256; then
    printf 'The tarball, ext4 image, and GPT disk all match.\n'
else
    exit 1
fi
