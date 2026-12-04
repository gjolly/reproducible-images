#!/usr/bin/env bash
set -euo pipefail

timeout=${BOOT_TIMEOUT:-120}
if [[ ! $timeout =~ ^[1-9][0-9]*$ ]]; then
    printf 'BOOT_TIMEOUT must be a positive number of seconds.\n' >&2
    exit 2
fi

scratch=$(mktemp -d)
qemu_pid=
cleanup() {
    if [[ -n $qemu_pid ]]; then
        kill -KILL "$qemu_pid" 2>/dev/null || true
        wait "$qemu_pid" 2>/dev/null || true
    fi
    rm -rf -- "$scratch"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

firmware=/usr/share/OVMF
cp -- "$firmware/OVMF_VARS_4M.fd" "$scratch/vars.fd"
qemu-img create -q -f qcow2 -F raw -b /disk.img "$scratch/disk.qcow2"

log=$scratch/serial.log
qemu-system-x86_64 \
    -machine q35,accel=kvm -cpu host -smp 2 -m 1024 \
    -display none -monitor none -serial stdio -nic none -no-reboot \
    -drive "if=pflash,format=raw,readonly=on,file=$firmware/OVMF_CODE_4M.fd" \
    -drive "if=pflash,format=raw,file=$scratch/vars.fd" \
    -drive "if=virtio,format=qcow2,file=$scratch/disk.qcow2" \
    </dev/null >"$log" 2>&1 &
qemu_pid=$!

deadline=$((SECONDS + timeout))
while (( SECONDS < deadline )) && kill -0 "$qemu_pid" 2>/dev/null; do
    if grep -Fq 'ubuntu login:' "$log"; then
        break
    fi
    sleep 1
done

if grep -Fq 'ubuntu login:' "$log"; then
    printf 'OVMF boot passed: Ubuntu reached the serial login prompt.\n'
else
    if kill -0 "$qemu_pid" 2>/dev/null; then
        printf 'OVMF boot timed out after %s seconds.\n' "$timeout" >&2
    else
        printf 'QEMU exited before Ubuntu reached the serial login prompt.\n' >&2
    fi
    tail -n 100 -- "$log" >&2
    exit 1
fi
