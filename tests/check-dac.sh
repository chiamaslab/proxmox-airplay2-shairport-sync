#!/usr/bin/env bash
# Run with bash tests/check-dac.sh. No Proxmox host or sound hardware needed.
set -eu
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
export work
mkdir "$work/by-path"
port="$work/by-path/pci-0000:00:14.0-usb-0:8.3:1.0"
ln -s ../controlC2 "$port"
ln -s /dev/null "$work/controlC2"
ln -s /dev/null "$work/pcmC2D0p"

# Redirect just the host device directory. Keep real /dev/snd paths in pct output.
sed 's|^snd=/dev/snd$|snd=$work|' "$(dirname "$0")/../scripts/check-dac.sh" > "$work/check"
pct() {
    [[ $* == 'config 501 --current 1' ]] || return 2
    printf '%s\n' "$fixture"
}
export -f pct
check() {
    local expected=$1 actual
    export fixture=$2
    shift 2
    if actual=$("$BASH" "$work/check" "$@" 2>&1); then
        [[ $actual == *"guest plughw:$expected,0"* ]] && return 0
    elif [[ $expected == reject && $actual == *check-dac:* ]]; then
        return 0
    fi
    printf 'Expected %s, got %s for %s\n' "$expected" "$actual" "$fixture" >&2
    exit 1
}

ctrl='lxc.mount.entry: /dev/snd/controlC2 dev/snd/controlC0 none bind,create=file'
pcm='lxc.mount.entry: /dev/snd/pcmC2D0p  dev/snd/pcmC0D0p  none bind,create=file'
raw="$ctrl
$pcm
lxc.mount.entry: /dev/snd/timer dev/snd/timer none bind,create=file"
native='dev0: path=/dev/snd/controlC2,gid=29,mode=0660
dev1: /dev/snd/pcmC2D0p,gid=29'
check 0 "$raw" 501 "$port"
check 2 "$native" 501 "$port"
check 2 "$native
lxc.mount.entry: /dev/snd/timer dev/snd/timer none bind,create=file" 501 "$port"
check reject "${native/C2/C12}" 501 "$port"
check reject "$native
lxc.mount.entry: /dev/snd dev/snd none bind,create=dir" 501 "$port"
check reject "${raw/C2/C12}" 501 "$port"
check reject "${raw/C0/C1}" 501 "$port"
check reject "${native/D0p/D0c}" 501 "$port"
check reject "$native
dev2: /dev/snd/controlC1" 501 "$port"
check reject "$raw
$ctrl" 501 "$port"
check reject "$ctrl" 501 "$port"
check reject "$raw" '501x' "$port"
check reject "$raw" 501 "$work/controlC2"
check reject "$raw" 501 "${port/8.3/8.4}"
check reject "$raw" 502 "$port"
check reject '' 501 "$port"
check reject "$ctrl
dev1: /dev/snd/pcmC2D0p" 501 "$port"
for card in 0 12; do
    other="$work/by-path/pci-0000:00:14.0-usbv2-0:5.1.$card:1.0"
    ln -s "../controlC$card" "$other"
    ln -s /dev/null "$work/controlC$card"
    ln -s /dev/null "$work/pcmC${card}D0p"
    check "$card" "${native//C2/C$card}" 501 "$other"
    check 0 "${raw//C2/C$card}" 501 "$other"
done
ln -s ../pcmC2D0p "${port/8.3/8.4}"
check reject "$raw" 501 "${port/8.3/8.4}"
unlink "$work/pcmC2D0p"
check reject "$raw" 501 "$port"
unlink "$work/controlC2"
check reject "$raw" 501 "$port"
printf 'DAC configuration checks passed.\n'
