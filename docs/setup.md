# Set up an AirPlay 2 zone with LXC bind mounts

[Project overview](../README.md) · [Three-zone configuration](original.md) · [Troubleshooting](#troubleshooting)

This is the bind-mount method I use for all three rooms. We'll set up **Kitchen** in Debian 12 container **501**. On the host, the kitchen adapter happens to be card **2**. The bind mounts give it the name **card 0** inside the container. That lets every room use `plughw:0,0` even when the host assigns different card numbers.

For the **untested alternative**, see [native Proxmox passthrough](native-passthrough.md). Use only one method per container.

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

Here `8.3` identifies a port in this USB layout, and `C2` means ALSA card 2 **on this boot**. Look for a playback entry for `02-00` in `/proc/asound/pcm`. The optional mapping checker supports playback device 0 only. Check the device files and their numeric group IDs.

```bash
ls -ln /dev/snd/controlC2 /dev/snd/pcmC2D0p /dev/snd/timer
```

The first node controls the card. The second sends audio to playback device 0. The final `p` means playback. The third is the shared ALSA timer used in the bind-mount setup.

## 2. Create a container

**On the Proxmox host**, use an unused ID and substitute your storage and bridge names. Connect the bridge to the same trusted LAN as the AirPlay sender. Download a Debian 12 standard template under **local → CT Templates → Templates**. Check its volume ID with `pveam list local`.

> [!IMPORTANT]
> The command below creates a **privileged container**. [Use this only in a trusted environment](https://github.com/proxmox/pve-docs/blob/master/pct.adoc#privileged-containers). Bind mounts preserve host ownership, so the host and guest audio group IDs must match for this example.
>
> My original creation command left the privilege mode implicit. [The default changed in Proxmox VE 9](https://github.com/proxmox/pve-container/blob/045dd6d6a753f58cd5467d2be84f5d72325fdb78/debian/changelog#L686-L690). An unprivileged guest needs a suitable group mapping or equivalent device permissions. Leave existing containers in their current mode.

My containers run with one core, 128 MB of RAM, a 2 GB disk and no swap. The example below uses those settings. If you need more space or RAM to compile the receiver, increase the allocation before building.

```bash
template=$(pveam list local | awk '/debian-12-standard_.*_amd64.tar/ {print $1; exit}')
test -n "$template" && pct create 501 "$template" \
  --hostname airplay-kitchen --ostype debian --unprivileged 0 \
  --cores 1 --memory 128 --swap 0 --rootfs local-lvm:2 \
  --features keyctl=1,nesting=1 \
  --net0 name=eth0,bridge=vmbr0,ip=dhcp,type=veth \
  --onboot 1 --startup order=31,up=8
```

Check that creation succeeded and leave the container stopped. The [feature settings](https://github.com/proxmox/pve-docs/blob/master/generated/pct.conf.5-opts.adoc) match my configuration. Nesting exposes some host information through `/proc` and `/sys`. The `keyctl` option applies only to unprivileged containers.

## 3. Bind the room's DAC to card 0

**On the host**, edit the active configuration in `/etc/pve/lxc/501.conf` while the guest is stopped. Back up any existing configuration outside `/etc/pve` first. Add the following lines once, above any snapshot sections.

```text
lxc.cgroup2.devices.allow: c 116:* rwm
lxc.mount.entry: /dev/snd/controlC2 dev/snd/controlC0 none bind,create=file
lxc.mount.entry: /dev/snd/pcmC2D0p  dev/snd/pcmC0D0p  none bind,create=file
lxc.mount.entry: /dev/snd/timer     dev/snd/timer     none bind,create=file
```

**Change only the host paths on the left.** If your DAC is card 1, use `/dev/snd/controlC1` and `/dev/snd/pcmC1D0p`. Keep `dev/snd/controlC0` and `dev/snd/pcmC0D0p` on the right in every room. Leave the timer line unchanged.

The first line allows access to all ALSA device numbers at the cgroup level. The three mount entries determine which device files appear in the guest. File permissions still apply. Avoid mounting the whole `/dev/snd` directory.

```bash
pct config 501
```

Compare the source paths with step 1. The optional [USB mapping check](../README.md#after-a-reboot) should report `plughw:0,0 (bind)`. Then start the container and enter its shell.

```bash
pct start 501
pct enter 501
```

## 4. Install the receiver

**Inside the container**, run these commands as root on a fresh Debian 12 system. Stop if any command fails. Verify the group ID on the sound devices matches the guest's `audio` group.

The build examples use [NQPTP 1.2.9](https://github.com/mikebrady/nqptp/tree/1.2.9) and [Shairport Sync 5.9](https://github.com/mikebrady/shairport-sync/tree/5.9). My installation notes didn't record the exact release versions. For an existing installation, read the [upstream upgrade notes](https://github.com/mikebrady/shairport-sync/blob/5.9/BUILD.md) before rebuilding.

```bash
ls -ln /dev/snd/
getent group audio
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

Turn the amplifier down first. **Inside the container**, check for `controlC0` and `pcmC0D0p` and test as the service account. These commands use card 0 in every room. Listen for the left and right channel names in the kitchen only.

```bash
ls -ln /dev/snd/controlC0 /dev/snd/pcmC0D0p
runuser -u shairport-sync -- amixer -c 0 scontrols
runuser -u shairport-sync -- speaker-test -D plughw:0,0 -c 2 -t wav -l 1
```

If the DAC starts muted, use `alsamixer -c 0` to unmute the output at a low level and repeat the test. See [volume and service restarts](original.md#volume-and-service-restarts) for the startup workaround.

Here is the kitchen configuration for `/etc/shairport-sync.conf`. My adapters have a mixer control called `Speaker`. Use the control name reported by `amixer` or omit `mixer_control_name` to use software volume.

```conf
general = {
  name = "Kitchen";
  output_backend = "alsa";
};

alsa = {
  output_device = "plughw:0,0";
  mixer_control_name = "Speaker";
};
```

If the service can't open the hardware mixer, add `mixer_device = "hw:0";` to the `alsa` block. See the [Shairport Sync ALSA settings](https://github.com/mikebrady/shairport-sync/blob/5.9/scripts/shairport-sync.conf).

```bash
systemctl enable --now shairport-sync
systemctl is-active avahi-daemon nqptp shairport-sync
```

Expect three `active` lines. Pick **Kitchen** on your phone and confirm that only the kitchen speakers play.

## 6. Add another room

Repeat the setup with a different container ID, hostname and DAC. Use that room's host card number on the left of the two bind mounts. Change the AirPlay `name` in the guest and keep `output_device = "plughw:0,0";`. See the [three-zone mapping table](original.md) for examples.

For a multi-room test, play music on an iPhone or iPad, open [AirPlay in Control Center](https://support.apple.com/en-us/105068) and select two rooms. You can also select an AirPlay 2 smart TV, Apple TV, HomePod or compatible speaker on the same network. Listen for the same track playing in sync.

## When a card number changes

The containers start automatically using the saved host paths. If the kitchen's USB port now points to card **1** instead of **2**, correct the host mapping before playing music.

1. Stop playback. Compare `ls -l /dev/snd/by-path/` with `pct config 501` on the host. Check every room because two cards may have swapped.
2. Shut down the affected containers with `pct shutdown 501`, substituting each ID. Back up their configurations outside `/etc/pve`.
3. In the active section of `/etc/pve/lxc/501.conf`, change the [two source paths](#3-bind-the-rooms-dac-to-card-0) to `/dev/snd/controlC1` and `/dev/snd/pcmC1D0p`. Keep the destinations at `C0`. Leave the timer, snapshot sections and Shairport Sync configuration alone.
4. Correct the other affected rooms. Run the [mapping check](../README.md#after-a-reboot) for each one, then start each container with `pct start 501`, substituting its ID. Test one room at a time at low volume.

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
