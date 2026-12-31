# Multi-room AirPlay 2 on Proxmox

![A phone streams to a home server with three USB audio adapters. Speakers play in the kitchen, on the porch and beside the pool.](docs/images/three-zones.jpg)

Start a song in the **Kitchen**, then add the **Porch** and **Patio** from the AirPlay menu on your phone. One Proxmox server drives all three zones through three USB sound cards.

I've used this setup regularly for about a year and it's been stable. The one thing worth checking after a server reboot is which USB card Linux assigned to each room.

**[Set up your first zone](docs/setup.md)** · [See the original configuration](docs/original.md) · [Check a USB mapping](#after-a-reboot)

## How the audio gets there

![AirPlay 2 over the LAN reaches three Proxmox containers. LXC 501 uses DAC port 8.3 for the kitchen, 502 uses 8.2 for the driveway and porch, and 503 uses 8.1 for the pool and patio.](docs/images/signal-path.svg)

Each room has its own Debian LXC container, IP address and USB digital-to-analog converter (DAC). The DAC feeds an amplifier or powered speakers. Pick one room in the AirPlay menu, or check several to play them together.

Inside each container, **Avahi** advertises the receiver on the local network. **[Shairport Sync](https://github.com/mikebrady/shairport-sync)** receives the stream, uses timing from **[NQPTP](https://github.com/mikebrady/nqptp)** to keep playback in sync, and sends the audio to the room's DAC through Linux's ALSA sound system.

## Build one room first

- **Server** — A Proxmox VE host with a Debian container on the same LAN as the AirPlay sender.
- **Audio** — One USB sound card per zone. The original setup uses C-Media adapters (`0d8c:0014`) on a powered USB 2.0 hub.
- **Speakers** — A line input on an amplifier or powered speakers for each zone.

Follow the [installation guide](docs/setup.md) to connect the first DAC, build the receiver and test left and right audio. Then repeat with a different container ID, USB port and AirPlay name. You can restart one room's receiver without stopping music in the others.

## After a reboot

**Label the physical ports.** A DAC can stay in the same USB socket and move from ALSA card 2 to card 0 when Linux redetects the hardware. A static container configuration could then play Kitchen audio by the pool.

On the Proxmox host, find the USB link for your room. From a copy of this repository, run the [read-only checker](scripts/check-dac.sh) with your container ID and the full path. Here is the kitchen example.

```bash
ls -l /dev/snd/by-path/
bash scripts/check-dac.sh 501 /dev/snd/by-path/pci-0000:00:14.0-usb-0:8.3:1.0
```

The checker expects one DAC per guest and playback device 0 (`pcmC…D0p`). It compares the control and playback nodes with the current Proxmox configuration, reports the expected guest ALSA device and exits nonzero on a mismatch. It doesn't change the configuration or test live audio.

[Fix a changed card number](docs/setup.md#when-a-card-number-changes) · [Troubleshoot discovery and audio](docs/setup.md#troubleshooting)

## About this repository

This is a build guide and a diagnostic script. The [original installation](docs/original.md) maps each DAC to card 0 inside its container. The [fresh install](docs/setup.md) uses Proxmox device passthrough and keeps the host card number. The year of use refers to the original installation.

To run the checker's tests without Proxmox or audio hardware, use `bash tests/check-dac.sh`.
