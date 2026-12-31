# Native Proxmox audio passthrough (untested)

[Project overview](../README.md) · [Deployed setup](setup.md)

**Untested in this project.** Try this only with a spare USB DAC and a new test container. Leave the deployed containers and their LXC bind mounts unchanged. Never combine the two mapping methods in one guest.

[Proxmox device passthrough](https://github.com/proxmox/pve-docs/blob/master/generated/pct.conf.5-opts.adoc) keeps the host's card number inside the guest. In this separate test setup, container **504** sees the spare DAC as card **4**, playback device **0**, so its ALSA address is `plughw:4,0`.

## Create a test container

**On the host**, confirm that `man pct.conf` lists `dev[n]`. [Identify the spare DAC's USB port](setup.md#1-identify-the-usb-port) and check that no other guest uses it. Substitute your own unused container ID, card number, bridge and storage names.

Download a Debian 12 standard template to `local` in the Proxmox UI. Run as root and leave automatic startup off.

```bash
template=$(pveam list local | awk '/debian-12-standard_.*_amd64.tar/ {print $1; exit}')
test -n "$template" && pct create 504 "$template" \
  --hostname airplay-test --ostype debian --unprivileged 1 \
  --cores 1 --memory 1024 --rootfs local-lvm:4 \
  --features nesting=1 \
  --net0 name=eth0,bridge=vmbr0,ip=dhcp,type=veth \
  --onboot 0
```

Once creation succeeds, look up the **guest's** audio group ID.

```bash
pct start 504
pct exec 504 -- getent group audio
pct shutdown 504
```

## Map the two devices

**On the host**, use the group ID from the previous step. For example, `audio:x:29:` means `gid=29`. Check that both device slots are free on the new guest.

```bash
pct set 504 \
  --dev0 path=/dev/snd/controlC4,gid=29,mode=0660 \
  --dev1 path=/dev/snd/pcmC4D0p,gid=29,mode=0660
pct config 504
```

From the repository on the host, check the saved mapping. Replace the example port with the spare DAC's full USB link.

```bash
bash scripts/check-dac.sh 504 /dev/snd/by-path/pci-0000:00:14.0-usb-0:8.4:1.0
```

Expect `plughw:4,0 (passthrough)` for this example. Resolve any mismatch before starting the guest.

```bash
pct start 504
pct enter 504
```

## Test the receiver

**Inside the test container**, verify both nodes belong to `audio` with `ls -l /dev/snd/`. Follow only [step 4 to install the receiver](setup.md#4-install-the-receiver), then return here. Turn down the amplifier and listen for the left and right channel names.

```bash
runuser -u shairport-sync -- speaker-test -D plughw:4,0 -c 2 -t wav -l 1
```

After local playback works, put the following in `/etc/shairport-sync.conf` using the same device you tested.

```conf
general = {
  name = "Test Speakers";
  service_type = "airplay2";
  output_backend = "alsa";
};

alsa = {
  output_device = "plughw:4,0";
};
```

```bash
systemctl enable --now shairport-sync
systemctl is-active avahi-daemon nqptp shairport-sync
```

Expect three `active` lines. Select **Test Speakers** from an AirPlay sender on the same LAN and confirm that only the spare setup plays.

## When the spare card number changes

1. Stop playback. On the host, shut down the test guest with `pct shutdown 504` if running. Resolve its USB link again.
2. [Update both device paths](#map-the-two-devices) with the new card number and keep the guest's audio group ID. Repeat the mapping check before starting the container.
3. Inside the guest, run `systemctl stop shairport-sync`. If card 4 became card 3, change `output_device` to `"plughw:3,0"` and repeat the speaker test with `-D plughw:3,0`.
4. Run `systemctl start shairport-sync` and check AirPlay playback again.
