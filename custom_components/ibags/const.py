"""Constants for the iBags BLE Bag Tracker integration."""
from __future__ import annotations

DOMAIN = "ibags"

DEFAULT_NAME = "Bags Tag"
MANUFACTURER = "Telink (generic)"
MODEL = "iTAG keyfinder (buttonless variant)"

# GATT layout of the buttonless Telink "iTAG" keyfinder (probed live: the
# ffe0 vendor/button service is present but dormant — no physical button).
#
# NOTE 0x2A06 (Alert Level) exists under BOTH 0x1802 and 0x1803 — always resolve
# it through its parent service, never by characteristic UUID alone.
VENDOR_SERVICE = "0000ffe0-0000-1000-8000-00805f9b34fb"     # Telink key service (dormant)
IMMEDIATE_ALERT_SERVICE = "00001802-0000-1000-8000-00805f9b34fb"  # write 0x01 = beep
LINK_LOSS_SERVICE = "00001803-0000-1000-8000-00805f9b34fb"  # beeps on link drop unless 0x00
ALERT_LEVEL_CHAR = "00002a06-0000-1000-8000-00805f9b34fb"
BATTERY_SERVICE = "0000180f-0000-1000-8000-00805f9b34fb"
BATTERY_CHAR = "00002a19-0000-1000-8000-00805f9b34fb"

# Connect-then-release: with no button to listen for, the integration never
# holds an idle GATT link. It connects only to beep (holding the link while
# ringing, since Immediate Alert stops on disconnect) or to read the battery,
# then releases — a connected tag stops advertising, which would starve room
# tracking and hog a proxy active-connection slot.
TICK_SECONDS = 60             # coordinator tick: room freshness + battery due-check
BATTERY_INTERVAL = 24 * 3600  # autonomous battery read cadence (when reachable)

# Room tracking (same approach as the sister itag/lefun_ring integrations):
# while DISCONNECTED the room is the freshest/strongest advert's scanner; while
# CONNECTED (ringing/battery read) the room is the proxy holding the link.
PROXY_ROOM_OVERRIDES: dict[str, str] = {}
ROOM_SWITCH_MARGIN = 8    # dBm a challenger must win by (anti flip-flop)
FRESH_WINDOW = 30.0       # a scanner only counts if it heard the tag this recently
RSSI_AGE_PENALTY = 1.0    # score = rssi - penalty * age_seconds

SERVICE_FIND = "find"
SERVICE_STOP = "stop"
SERVICE_READ_BATTERY = "read_battery"
