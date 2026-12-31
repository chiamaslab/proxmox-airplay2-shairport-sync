#!/usr/bin/env bash
# Compare one USB port with the current Proxmox configuration, without starting the CT.
set -eu

fail() {
    printf 'check-dac: %s\n' "$*" >&2
    exit 1
}

[[ $# == 2 ]] || fail "Usage: bash $0 CTID /dev/snd/by-path/<USB-port>"
ct=$1
port=$2
snd=/dev/snd
[[ $ct =~ ^[1-9][0-9]{2,8}$ ]] || fail "Expected a CT ID from 100 to 999999999"
usb_path='^[[:alnum:]_.:-]+-usb(v[0-9]+)?-[0-9]+:[0-9]+(\.[0-9]+)*:[0-9]+\.[0-9]+$'
[[ ${port%/*} == "$snd/by-path" && ${port##*/} =~ $usb_path ]] ||
    fail "Expected one USB link in $snd/by-path/"
target=$(readlink "$port") || fail "Missing USB link: $port"
[[ ( ${target%/*} == .. || ${target%/*} == "$snd" ) && ${target##*/} =~ ^controlC(0|[1-9][0-9]*)$ ]] ||
    fail "Expected a sound card control node, got $target"
card=${BASH_REMATCH[1]}
[[ -c $port ]] || fail "Missing control device: $snd/controlC$card"
[[ -c $snd/pcmC${card}D0p ]] || fail "Missing playback device: $snd/pcmC${card}D0p"

config=$(pct config "$ct" --current 1) || fail "Cannot read current configuration for CT $ct"
control=/dev/snd/controlC$card
playback=/dev/snd/pcmC${card}D0p
controls=0
outputs=0
method=

# Bind mounts rename both guest nodes to card 0. Proxmox devN entries
# keep the host paths, with or without the optional "path=" prefix.
while read -r key src dst fs opts _; do
    if [[ $key == lxc.mount.entry: ]]; then
        dst=/${dst#/}
        [[ $src/ == /dev/snd/* || $dst/ == /dev/snd/* ]] || continue
        [[ $fs == none && ,$opts, == *,bind,* ]] || fail "Unexpected sound mount: $src $dst"
        kind=bind
    elif [[ $key =~ ^dev[0-9]+:$ ]]; then
        [[ ,$src, =~ ,(path=)?(/dev/snd(/[^,]*)?), ]] || continue
        src=${BASH_REMATCH[2]}
        dst=$src
        kind=passthrough
    else
        continue
    fi

    [[ $src == /dev/snd/timer && $dst == "$src" ]] && continue
    [[ -z $method || $kind == "$method" ]] || fail "CT $ct mixes sound mapping methods"
    method=$kind
    if [[ $method == bind ]]; then
        guest=0
    else
        guest=$card
    fi
    case "$src:$dst" in
        "$control:/dev/snd/controlC$guest") ((++controls)) ;;
        "$playback:/dev/snd/pcmC${guest}D0p") ((++outputs)) ;;
        *) fail "CT $ct has an unexpected mapping $src -> $dst. Expected $control and $playback." ;;
    esac
done <<< "$config"

[[ $controls == 1 && $outputs == 1 ]] ||
    fail "CT $ct needs exactly one mapping each for $control and $playback"
printf 'OK: CT %s config maps %s and %s to guest plughw:%s,0 (%s).\n' \
    "$ct" "$control" "$playback" "$guest" "$method"
printf 'Configuration only. Live mounts, permissions and playback were not tested.\n'
