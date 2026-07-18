# ibags

**A $2 buttonless BLE keyfinder as a bag tracker for Home Assistant — room-aware presence, a find-my beeper, and battery reporting. No cloud, no vendor app.**

[![License: AGPL v3](https://img.shields.io/badge/License-AGPL_v3-blue.svg)](LICENSE)
![Platform: Home Assistant](https://img.shields.io/badge/platform-Home%20Assistant-41BDF5.svg)
![No cloud](https://img.shields.io/badge/cloud-none-success.svg)

📖 **[Project site & write-up →](https://jphein.github.io/ibags/)**

Drop a cheap Telink "iTAG" keyfinder into a bag. Your existing ESPHome
Bluetooth proxies hear its advertisements, so Home Assistant always knows
*which room the bag is in* and *whether it left home* — and can beep it on
demand when it's hiding under a coat.

## What's in here

| Path | What |
|---|---|
| `custom_components/ibags/` | The HA integration: device_tracker, room sensor, find/stop beeper, battery, last-seen |
| `esphome/ibags-ring-node.yaml` | Optional ESP32 node that does ring + battery on-device instead (no custom integration needed) |
| `ha-packages/bags_tag.yaml` | Example YAML package for the ESPHome-node path (wrappers, daily battery poll) |
| `dashboards/ibags-dashboard.json` | Example "iBags" dashboard (sections layout) |
| `docs/` | The project site (GitHub Pages) |

## The hardware

Any of the ubiquitous Telink-family "iTAG" keyfinders (~$2, coin cell). This
project targets the **buttonless** variant, but works with the button ones
too (the button just goes unused — see the sister
[itags](https://github.com/jphein/itags) project if you want button → action).

| Service | Char | Use |
|---|---|---|
| `180F` Battery | `2A19` | battery % (read over a connection) |
| `1802` Immediate Alert | `2A06` | write `0x01` = beep, `0x00` = silence |
| `1803` Link Loss | `2A06` | written to `0x00` on every connect so our own disconnects never false-beep |
| `FFE0` vendor | `FFE1` | button notify — dormant on buttonless units |

## How it works

**Connect-then-release.** The tag advertises freely; every Bluetooth proxy
that hears it becomes a room vote (strongest fresh signal wins, with
hysteresis so the room doesn't flip-flop at boundaries). A GATT link is
opened *only* to beep or read the battery, then released — a connected tag
stops advertising and would hog a proxy's active-connection slot.

```
 bag (iTAG) ─ advertisements ──> bluetooth_proxy nodes ──> HA bluetooth stack
     ^                                                          │
     └── on-demand GATT (beep 1802/2A06, battery 180F/2A19) <───┘
```

## Install

### HACS (custom repository)

[![Open your Home Assistant instance and add this repository inside HACS](https://my.home-assistant.io/badges/hacs_repository.svg)](https://my.home-assistant.io/redirect/hacs_repository/?owner=jphein&repository=ibags&category=integration)

Or manually: HACS → ⋮ → *Custom repositories* → `https://github.com/jphein/ibags`,
category *Integration* → install → restart HA. Then *Settings → Devices &
services → Add integration → iBags* (the tag is usually auto-discovered; you
can also type its MAC).

### Entities you get

`device_tracker` (home/away) · `sensor` room / last seen / battery / signal ·
`button` find / stop ringing / read battery · `binary_sensor` ringing /
connected · services `ibags.find`, `ibags.stop`, `ibags.read_battery`.

## Sister projects

- [itags](https://github.com/jphein/itags) — iTag keyfinders as room-aware *buttons* (the button-variant siblings)
- [smartring](https://github.com/jphein/smartring) — a $20 BLE smart ring, liberated
- [moyoung-watch](https://github.com/jphein/moyoung-watch) — a $25 BLE smartwatch, liberated

## License

[AGPL-3.0](LICENSE). Not affiliated with any iTAG vendor; "iTAG" is a generic
name used by many manufacturers.
