# The original three-zone installation

[Project overview](../README.md) · [Fresh install guide](setup.md) · [Recover after renumbering](#recover-after-renumbering)

Three C-Media USB sound cards, similar to [this adapter](https://www.amazon.com/dp/B01N905VOY), share a powered USB 2.0 hub on one Proxmox host. Each Debian container has one core, 128 MB of RAM, a 2 GB disk and no swap. Those are the original running settings. For a new source build, the [setup guide](setup.md) allocates more room to compile.

| AirPlay name | Container | USB path suffix | Host card on one boot | Guest device |
| --- | --- | --- | --- | --- |
| Kitchen | 501 | `usb-0:8.3:1.0` | 2 | `plughw:0,0` |
| Driveway / Porch | 502 | `usb-0:8.2:1.0` | 1 | `plughw:0,0` |
| Pool / Patio | 503 | `usb-0:8.1:1.0` | 0 | `plughw:0,0` |

## Why every guest uses card 0

The original configuration uses LXC bind mounts to give each adapter the same filenames **inside its own container**. For example, on this boot the kitchen's USB port points to `controlC2` on the host. Here are the audio mounts from that container.

```text
lxc.mount.entry: /dev/snd/controlC2 dev/snd/controlC0 none bind,create=file
lxc.mount.entry: /dev/snd/pcmC2D0p  dev/snd/pcmC0D0p  none bind,create=file
lxc.mount.entry: /dev/snd/timer     dev/snd/timer     none bind,create=file
```

Read a row from left to right. The first path selects the host device. The second gives it a name relative to the guest's root. The guest opens `plughw:0,0` in all three rooms even though the host paths differ.

The original cgroup rule, `lxc.cgroup2.devices.allow: c 116:* rwm`, covers **all ALSA device numbers**. Bind mounts also depend on the guest having permission to use the host's device nodes. For new containers, [pass through just the two devices](setup.md#3-pass-the-dac-through) with the guest's audio group. Use one mapping method per container.

## Volume and service restarts

The kitchen receiver used the following settings in `/etc/shairport-sync.conf`.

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

The adapters sometimes booted muted. The original systemd pre-start script tried the `Speaker` and `PCM` controls and forced full volume at every start. Before adopting that workaround, check `amixer -c 0 scontrols` and set a comfortable level with `alsamixer -c 0`. If using the hardware mixer with `plughw:0,0`, set `mixer_device = "hw:0";` in the ALSA block and use the control name your card reports. For software volume, omit the mixer settings.

The original service also had a five-second restart delay on failure. The [Shairport Sync 5.9 systemd unit](https://github.com/mikebrady/shairport-sync/blob/5.9/scripts/shairport-sync.service.in) already includes that behavior.

## Recover after renumbering

Suppose the kitchen port now points to `controlC1` instead of `controlC2`.

1. Stop playback and check each USB link on the host against `pct config 501`, `pct config 502` and `pct config 503`. Identify all affected guests before changing any of them.
2. Shut down the affected containers with `pct shutdown <ID>`. Save a copy of each configuration outside `/etc/pve`.
3. For the kitchen, edit the two **source** paths in the active section of `/etc/pve/lxc/501.conf` to use `/dev/snd/controlC1` and `/dev/snd/pcmC1D0p`. Leave both guest names at `C0`. Preserve any snapshot sections. Correct the other affected rooms using their own paths.
4. Run the [mapping checker](../README.md#after-a-reboot) for each room. Start each corrected guest with `pct start <ID>`, then test at low volume.

For a direct audio test, enter the container and release the DAC before playing the left and right channel names.

```bash
systemctl stop shairport-sync
runuser -u shairport-sync -- speaker-test -D plughw:0,0 -c 2 -t wav -l 1
systemctl start shairport-sync
```

### Why the check is read-only

Proxmox [generates the LXC runtime configuration before running the pre-start hook](https://github.com/proxmox/pve-container/blob/045dd6d6a753f58cd5467d2be84f5d72325fdb78/src/PVE/LXC.pm#L3258-L3290). Rewriting the saved configuration in that hook can leave the current start using the previous mapping. Check the port and correct the configuration before starting the guest.
