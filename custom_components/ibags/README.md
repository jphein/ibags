# `ibags` custom integration

A buttonless Telink "iTAG" keyfinder as a bag tracker, over HA's Bluetooth
stack (ESPHome Bluetooth proxies or a local adapter). Connect-then-release:
the tag advertises freely (room tracking) and only gets a GATT link while
ringing or during a battery read.

| Entity | What |
|---|---|
| `device_tracker.*` | home / not_home from BLE advertisements |
| `sensor.*_room` | room = proxy hearing it strongest (hysteresis + age penalty) |
| `sensor.*_last_seen` | timestamp of the last advert — freezes when the bag leaves |
| `sensor.*_battery` | GATT `180F/2A19`; auto-read daily when reachable (diagnostic) |
| `sensor.*_signal` | nearest-scanner RSSI (diagnostic) |
| `button.*_find` / `button.*_stop_ringing` | beep / silence (Immediate Alert `1802/2A06`) |
| `button.*_read_battery` | silent on-demand battery read (diagnostic) |
| `binary_sensor.*_ringing` | beep active |
| `binary_sensor.*_connected` | GATT link held (diagnostic) |

Services: `ibags.find`, `ibags.stop`, `ibags.read_battery` (all take an
optional `device_id`).

Behavior notes:
- Link Loss (`1803/2A06`) is written to `0x00` on every connect, so
  integration-caused disconnects never false-beep the tag.
- While ringing the tag can't advertise — the room freezes on the proxy
  holding the link until you stop the beep.
- MACs on these tags are static in practice but *may* rotate after a battery
  swap — re-add the tag if it goes permanently "away" after a new cell.
