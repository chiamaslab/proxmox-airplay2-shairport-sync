# My three-zone configuration

[Project overview](../README.md) · [Set up a zone with bind mounts](setup.md) · [Recover after renumbering](#recover-after-renumbering)

Three C-Media USB sound cards, similar to [this adapter](https://www.amazon.com/dp/B01N905VOY), share a powered USB 2.0 hub on one Proxmox host. Each Debian container has one core, 128 MB of RAM, a 2 GB disk and no swap. Each DAC feeds its own stereo amp in the rack.

| AirPlay name | Container | USB path suffix | Host card on one boot | Guest device |
| --- | --- | --- | --- | --- |
| Kitchen | 501 | `usb-0:8.3:1.0` | 2 | `plughw:0,0` |
| Driveway / Porch | 502 | `usb-0:8.2:1.0` | 1 | `plughw:0,0` |
| Pool / Patio | 503 | `usb-0:8.1:1.0` | 0 | `plughw:0,0` |

The [flowchart](../README.md#how-the-audio-gets-there) uses **Living Room** as an example name for zone 502. In my installation, that output serves the driveway and porch.

## Why every guest uses card 0

LXC bind mounts give each adapter the same filenames **inside its own container**. For example, on this boot the kitchen's USB port points to `controlC2` on the host. Here are the audio settings for container 501.

```text
lxc.cgroup2.devices.allow: c 116:* rwm
lxc.mount.entry: /dev/snd/controlC2 dev/snd/controlC0 none bind,create=file
lxc.mount.entry: /dev/snd/pcmC2D0p  dev/snd/pcmC0D0p  none bind,create=file
lxc.mount.entry: /dev/snd/timer     dev/snd/timer     none bind,create=file
```

Read each mount entry from left to right. The first path selects the host device. The second gives it a name relative to the guest's root. The guest opens `plughw:0,0` in all three rooms even though the host paths differ.

The cgroup rule covers **all ALSA device numbers**. The mounted device files retain their host ownership and permissions. See the [container setup and permissions](setup.md#2-create-a-container) before copying these settings.

## Volume and service restarts

The kitchen receiver uses the following settings in `/etc/shairport-sync.conf`.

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

These adapters sometimes boot muted. My systemd drop-in, `/etc/systemd/system/shairport-sync.service.d/10-alsa-unmute.conf`, runs a helper before each start.

```ini
[Service]
ExecStartPre=/usr/local/sbin/alsa-unmute.sh 0
```

The helper in my installation unmutes `Speaker` and `PCM` if present and sets them to 100%. That can be loud on a different amp. If you need this workaround, turn down the amp, check `amixer -c 0 scontrols` and set a comfortable level with `alsamixer -c 0`. This example for a card with a `Speaker` switch preserves the current volume.

```bash
#!/bin/bash
amixer -c "${1:-0}" sset Speaker unmute
```

Save the helper as `/usr/local/sbin/alsa-unmute.sh` and run `chmod +x /usr/local/sbin/alsa-unmute.sh` before enabling the drop-in. Run `systemctl daemon-reload` after adding it. A failing pre-start command prevents the receiver from starting.

The original service also had a five-second restart delay on failure. The [Shairport Sync 5.9 systemd unit](https://github.com/mikebrady/shairport-sync/blob/5.9/scripts/shairport-sync.service.in) already includes that behavior.

## Recover after renumbering

Follow the [host recovery steps](setup.md#when-a-card-number-changes) to update the two source paths in each affected container's configuration. All three receivers keep using `plughw:0,0`.

For a direct audio test, enter the container and release the DAC before playing the left and right channel names.

```bash
systemctl stop shairport-sync
runuser -u shairport-sync -- speaker-test -D plughw:0,0 -c 2 -t wav -l 1
systemctl start shairport-sync
```

### Why the check is read-only

Proxmox [generates the LXC runtime configuration before running the pre-start hook](https://github.com/proxmox/pve-container/blob/045dd6d6a753f58cd5467d2be84f5d72325fdb78/src/PVE/LXC.pm#L3258-L3290). Rewriting the saved configuration in that hook can leave the current start using the previous mapping. Check the port and correct the configuration before starting the guest.
