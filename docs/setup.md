# Set up one AirPlay 2 zone

[Project overview](../README.md) · [Original installation](original.md) · [Troubleshooting](#troubleshooting)

This walkthrough builds **Kitchen** in a fresh Debian 12 container. The examples use sound card **2**, playback device **0** and container **501**. Substitute your own numbers throughout.

The commands target [NQPTP 1.2.9](https://github.com/mikebrady/nqptp/tree/1.2.9) and [Shairport Sync 5.9](https://github.com/mikebrady/shairport-sync/tree/5.9). These are example versions for a new install. If you already run an older release, read the [upstream upgrade notes](https://github.com/mikebrady/shairport-sync/blob/5.9/BUILD.md) first. Version 5 changed the build options, configuration and service units.

## 1. Identify the USB port

**On the Proxmox host**, connect one adapter at a time. Label the hub socket and the cable that runs to its amplifier. Keep the hub on the same host port.

```bash
ls -l /dev/snd/by-path/
cat /proc/asound/pcm
```

For example, the kitchen adapter might show up like this.

```text
pci-0000:00:14.0-usb-0:8.3:1.0 -> ../controlC2
```

Here `8.3` identifies a port in this USB layout, and `C2` means ALSA card 2 **on this boot**. Look for a playback entry for `02-00` in `/proc/asound/pcm`. The optional mapping checker supports playback device 0 only. Check that both device nodes exist.

```bash
ls -l /dev/snd/controlC2 /dev/snd/pcmC2D0p
```

The first node controls the card. The second sends audio to playback device 0. The final `p` means playback. A node ending in `c` is for capture.

## 2. Create a container

**On the host**, use a Proxmox VE version that lists `dev[n]` in `man pct.conf`. Create an unprivileged Debian 12 container in the web UI or use the commands below as root. Use an unused ID, your bridge and your storage names. Connect the bridge to the same trusted LAN as the AirPlay sender.

Download a Debian 12 standard template under **local → CT Templates → Templates**. Find its volume ID with `pveam list local`. This example selects the first matching local Debian 12 template and reserves extra RAM and disk for compilation.

```bash
template=$(pveam list local | awk '/debian-12-standard_.*_amd64.tar/ {print $1; exit}')
test -n "$template" && pct create 501 "$template" \
  --hostname airplay-kitchen --ostype debian --unprivileged 1 \
  --cores 1 --memory 1024 --rootfs local-lvm:4 \
  --features nesting=1 \
  --net0 name=eth0,bridge=vmbr0,ip=dhcp,type=veth \
  --onboot 0
```

Nesting lets systemd isolate services and exposes some host information through `/proc` and `/sys`. See the [Proxmox feature options](https://github.com/proxmox/pve-docs/blob/master/generated/pct.conf.5-opts.adoc). Leave automatic startup off while checking the routing.

After confirming that creation succeeded, start the new container, read the **guest's** audio group ID, then shut it down.

```bash
pct start 501
pct exec 501 -- getent group audio
pct shutdown 501
```

A result like `audio:x:29:` means the group ID is 29. Use the actual ID below.

## 3. Pass the DAC through

**On the host**, use [Proxmox device passthrough](https://github.com/proxmox/pve-docs/blob/master/generated/pct.conf.5-opts.adoc) to give the stopped container access to the two sound devices. These commands assume the new container's `dev0` and `dev1` slots are free.

```bash
pct set 501 \
  --dev0 path=/dev/snd/controlC2,gid=29,mode=0660 \
  --dev1 path=/dev/snd/pcmC2D0p,gid=29,mode=0660
pct config 501
```

Confirm the device paths. If you have the repository on the host, you can also run the [USB mapping check](../README.md#after-a-reboot). Then start the container and enter its shell.

```bash
pct start 501
pct enter 501
```

## 4. Install the receiver

**Inside the container**, run the following blocks as root on a fresh Debian 12 system. Stop if any command fails. Check that the device files belong to the `audio` group.

```bash
ls -l /dev/snd/
apt-get update
apt-get install -y --no-install-recommends \
  build-essential git ca-certificates pkg-config autoconf automake libtool \
  alsa-utils libasound2-dev libsoxr-dev libpopt-dev libconfig-dev \
  avahi-daemon avahi-utils libavahi-client-dev libssl-dev \
  libplist-dev libplist-utils xxd libsodium-dev uuid-dev libgcrypt20-dev \
  libavutil-dev libavcodec-dev libavformat-dev libswresample-dev
systemctl enable --now avahi-daemon
```

Install [NQPTP](https://github.com/mikebrady/nqptp/blob/1.2.9/README.md) first. It monitors the network clock used for AirPlay 2 timing.

```bash
cd /usr/local/src
git clone --depth 1 --branch 1.2.9 https://github.com/mikebrady/nqptp.git
cd nqptp
autoreconf -fi
./configure --with-systemd-startup
make
make install
systemctl daemon-reload
systemctl enable --now nqptp
nqptp -V
```

Build [Shairport Sync](https://github.com/mikebrady/shairport-sync/blob/5.9/BUILD.md) with AirPlay 2, Avahi and ALSA enabled.

```bash
cd /usr/local/src
git clone --depth 1 --branch 5.9 https://github.com/mikebrady/shairport-sync.git
cd shairport-sync
autoreconf -fi
./configure --sysconfdir=/etc --with-systemd-startup --with-airplay-2 \
  --with-alsa --with-soxr --with-avahi --with-ssl=openssl
make
make SHELL=/bin/bash install
systemctl daemon-reload
shairport-sync -V
id shairport-sync
```

Both version strings should include `smi11`, the shared memory interface used by this pair. Verify that the `shairport-sync` service account belongs to `audio`.

## 5. Test the speakers and name the room

**Inside the container**, turn the amplifier down first. Use the same account that will run the service. This test plays spoken left and right channel names once, without needing an AirPlay sender.

```bash
runuser -u shairport-sync -- speaker-test -D plughw:2,0 -c 2 -t wav -l 1
```

**Which number goes in `plughw:2,0`?** The first number is the sound card the container sees. This guide passes card 2 through under its own name, so the kitchen uses `plughw:2,0`. In [my original setup](original.md#why-every-guest-uses-card-0), each container calls its own sound card 0, so every room uses `plughw:0,0`. The second number selects the playback device on that card.

If the DAC is muted, inspect `amixer -c 2 scontrols` and use `alsamixer -c 2` to unmute the appropriate output at a low level. Fix local playback before proceeding.

Use this as the complete contents of `/etc/shairport-sync.conf` on the new guest. The installer leaves a reference copy at `/etc/shairport-sync.conf.sample`. Set a unique AirPlay name and match `output_device` to the successful speaker test.

```conf
general = {
  name = "Kitchen";
  service_type = "airplay2";
  output_backend = "alsa";
};

alsa = {
  output_device = "plughw:2,0";
};
```

This uses software volume control. If you prefer a hardware mixer, confirm its name first and consult the [ALSA settings](https://github.com/mikebrady/shairport-sync/blob/5.9/scripts/shairport-sync.conf).

```bash
systemctl enable --now shairport-sync
systemctl is-active avahi-daemon nqptp shairport-sync
```

Expect three `active` lines. Pick **Kitchen** on your phone and confirm that only the kitchen speakers play. Repeat for each additional zone, giving it a distinct hostname, network identity, DAC and AirPlay name. Finally, select two rooms together and listen for sync.

To have the zone start with the server, leave the container with `exit` and run `pct set 501 --onboot 1` on the host. Automatic startup uses the saved card numbers. If a wrong-room start would be disruptive, keep automatic startup off and check each mapping before starting the guests.

## When a card number changes

1. Stop playback. On the host, inspect `ls -l /dev/snd/by-path/` and `pct config 501`. Check all zones because two cards may have swapped.
2. Shut down affected containers with `pct shutdown 501`, substituting each ID. For the original bind mounts, follow the [card 0 recovery notes](original.md#recover-after-renumbering) instead of the remaining steps.
3. Repeat [the passthrough step](#3-pass-the-dac-through) with both updated paths, keeping each guest's group ID. Check the mappings before starting the guests.
4. Inside each affected guest, stop the receiver with `systemctl stop shairport-sync`. Change the card number in `output_device`, run the speaker test with that number, then run `systemctl start shairport-sync`.

## Troubleshooting

Run these checks inside the affected guest.

| Symptom | Where to look |
| --- | --- |
| Room missing from AirPlay | Check `systemctl status avahi-daemon shairport-sync`. Run `avahi-browse -rt _airplay._tcp` from another Linux machine on the LAN with Avahi tools. Check multicast DNS and Wi-Fi client isolation. |
| Room appears but won't play in a group | Check `systemctl status nqptp`, then both `-V` outputs. NQPTP needs exclusive use of UDP ports 319 and 320 in its guest and [traffic in both directions](https://github.com/mikebrady/nqptp/blob/1.2.9/README.md#firewall) on the LAN. |
| Permission denied | Compare `id shairport-sync` with `ls -ln /dev/snd/`. The numeric audio group must match. |
| Device busy or silent | End the stream and stop Shairport Sync before the speaker test. Check the DAC mixer, amplifier input and cable. Start the service again afterward. |

For recent logs from this boot, run the following command.

```bash
journalctl -b -u shairport-sync -u nqptp -u avahi-daemon -n 80 --no-pager
```
