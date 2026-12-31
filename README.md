# Multi-room AirPlay 2 on Proxmox

![A phone streams music to a central rack of audio equipment. Ceiling speakers play in the kitchen, on the porch and over the pool patio.](docs/images/three-zones.jpg)

Start a song in the **Kitchen**, then add the **Porch** and **Patio** from the AirPlay menu on your phone. One Proxmox server, three USB sound cards and a rack of small stereo amps drive the ceiling speakers throughout the house.

I've used this three-zone setup regularly for about a year and it's been stable. The one thing worth checking after a server reboot is which USB card Linux assigned to each room.

**[Set up your first zone](docs/setup.md)** · [See my three-zone configuration](docs/original.md) · [Check a USB mapping](#after-a-reboot)

## How the audio gets there

![AirPlay reaches three Proxmox containers. Each sends audio through its own USB sound card and stereo amp to the ceiling speakers in its zone.](docs/images/signal-path.svg)

Each zone appears as a separate AirPlay destination. Pick **Kitchen**, for example, and the phone streams to container 501 on the server. The USB sound card on port 8.3 acts as a digital-to-analog converter (DAC). A short cable carries its analog signal to the kitchen amp in the rack. From there, speaker wire runs to the kitchen ceiling.

Each Debian container runs **Avahi** to advertise the room on the network and **[Shairport Sync](https://github.com/mikebrady/shairport-sync)** to receive the music. When you select several rooms, Shairport Sync uses timing from **[NQPTP](https://github.com/mikebrady/nqptp)** to keep them in sync.

## Build one room first

The server and powered USB hub are shared. For each room, add one Debian LXC container on your home network and wire up the following hardware.

1. **USB sound card** — Plug one adapter into the powered hub. I use C-Media adapters (`0d8c:0014`).
2. **Stereo amp** — One inexpensive option is the [Fosi Audio TB10A](https://www.amazon.com/Audio-Amplifier-Receiver-Integrated-Speakers/dp/B076P2VS9H). Use a 3.5 mm stereo to dual RCA cable to connect the sound card's output to the amp's [left and right inputs](https://fosiaudio.com/products/home-audio-amplifier-receiver-tb10a).
3. **Ceiling speakers** — Run speaker wire from the amp's left and right outputs to the passive ceiling speakers in that room. Label both ends of each run so you can trace it back to the rack.

Follow the [installation guide](docs/setup.md) to connect the first DAC, build the receiver and test left and right audio. Then repeat with a different container ID, USB port and AirPlay name. You can restart one room's receiver without stopping music in the others.

## After a reboot

**Label the physical ports.** Linux can change a sound card's number after a reboot even if it stays in the same USB socket. If two cards swap numbers, selecting Kitchen could start music by the pool.

On the Proxmox host, find the USB link for your room. From a copy of this repository, run the [read-only checker](scripts/check-dac.sh) with your container ID and the full path. Here is the kitchen example.

```bash
ls -l /dev/snd/by-path/
bash scripts/check-dac.sh 501 /dev/snd/by-path/pci-0000:00:14.0-usb-0:8.3:1.0
```

The checker tells you whether the container is configured for the card in that USB port. It assumes one card per container and playback device 0. It won't change any settings or play sound.

[Fix a changed card number](docs/setup.md#when-a-card-number-changes) · [Troubleshoot discovery and audio](docs/setup.md#troubleshooting)
