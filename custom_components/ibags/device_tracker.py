"""Device tracker: home while any Bluetooth scanner hears the bag.

The sister itag/lefun_ring integrations stop at a room sensor; a bag's first
job is home/away, so this integration adds a real tracker entity on top of
the same advertisement data.
"""
from __future__ import annotations

from homeassistant.components.device_tracker import SourceType
from homeassistant.components.device_tracker.config_entry import TrackerEntity
from homeassistant.config_entries import ConfigEntry
from homeassistant.const import STATE_HOME, STATE_NOT_HOME
from homeassistant.core import HomeAssistant
from homeassistant.helpers.entity_platform import AddEntitiesCallback

from .const import DOMAIN
from .coordinator import IBagsCoordinator
from .entity import IBagsEntity


async def async_setup_entry(
    hass: HomeAssistant, entry: ConfigEntry, async_add_entities: AddEntitiesCallback
) -> None:
    coordinator: IBagsCoordinator = hass.data[DOMAIN][entry.entry_id]
    async_add_entities([IBagsTracker(coordinator)])


class IBagsTracker(IBagsEntity, TrackerEntity):
    """Presence from BLE advertisements (or an active link we hold)."""

    _attr_name = "Tracker"
    _attr_icon = "mdi:bag-checked"

    def __init__(self, coordinator: IBagsCoordinator) -> None:
        super().__init__(coordinator, "tracker")

    @property
    def source_type(self) -> SourceType:
        return SourceType.BLUETOOTH_LE

    @property
    def location_name(self) -> str:
        return STATE_HOME if self.coordinator.home else STATE_NOT_HOME
