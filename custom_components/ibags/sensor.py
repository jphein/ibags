"""Sensors: room, signal strength, battery, and last-seen timestamp."""
from __future__ import annotations

from homeassistant.components.sensor import (SensorDeviceClass, SensorEntity,
                                             SensorStateClass)
from homeassistant.config_entries import ConfigEntry
from homeassistant.const import PERCENTAGE, SIGNAL_STRENGTH_DECIBELS_MILLIWATT, EntityCategory
from homeassistant.core import HomeAssistant
from homeassistant.helpers.entity_platform import AddEntitiesCallback

from .const import DOMAIN
from .coordinator import IBagsCoordinator
from .entity import IBagsEntity


async def async_setup_entry(
    hass: HomeAssistant, entry: ConfigEntry, async_add_entities: AddEntitiesCallback
) -> None:
    coordinator: IBagsCoordinator = hass.data[DOMAIN][entry.entry_id]
    async_add_entities([
        IBagsRoomSensor(coordinator),
        IBagsRssiSensor(coordinator),
        IBagsBatterySensor(coordinator),
        IBagsLastSeenSensor(coordinator),
    ])


class IBagsRoomSensor(IBagsEntity, SensorEntity):
    """Which room the bag is in — the proxy hearing (or holding) it."""

    _attr_name = "Room"
    _attr_icon = "mdi:bag-personal"

    def __init__(self, coordinator: IBagsCoordinator) -> None:
        super().__init__(coordinator, "room")

    @property
    def native_value(self):
        return (self.coordinator.data or {}).get("room")

    @property
    def extra_state_attributes(self):
        data = self.coordinator.data or {}
        return {
            "nearest_proxy": data.get("nearest_proxy"),
            "proxies": data.get("proxies"),
            "proxy_ages_s": data.get("proxy_ages_s"),
        }


class IBagsRssiSensor(IBagsEntity, SensorEntity):
    _attr_name = "Signal"
    _attr_device_class = SensorDeviceClass.SIGNAL_STRENGTH
    _attr_state_class = SensorStateClass.MEASUREMENT
    _attr_native_unit_of_measurement = SIGNAL_STRENGTH_DECIBELS_MILLIWATT
    _attr_entity_category = EntityCategory.DIAGNOSTIC

    def __init__(self, coordinator: IBagsCoordinator) -> None:
        super().__init__(coordinator, "rssi")

    @property
    def native_value(self):
        return (self.coordinator.data or {}).get("nearest_rssi")


class IBagsBatterySensor(IBagsEntity, SensorEntity):
    """Battery % via GATT 180F/2A19 — stays unavailable on variants without it."""

    _attr_name = "Battery"
    _attr_device_class = SensorDeviceClass.BATTERY
    _attr_state_class = SensorStateClass.MEASUREMENT
    _attr_native_unit_of_measurement = PERCENTAGE
    _attr_entity_category = EntityCategory.DIAGNOSTIC

    def __init__(self, coordinator: IBagsCoordinator) -> None:
        super().__init__(coordinator, "battery")

    @property
    def available(self) -> bool:
        return super().available and (self.coordinator.data or {}).get("battery") is not None

    @property
    def native_value(self):
        return (self.coordinator.data or {}).get("battery")


class IBagsLastSeenSensor(IBagsEntity, SensorEntity):
    """When any scanner last heard the tag — freezes when the bag leaves."""

    _attr_name = "Last seen"
    _attr_device_class = SensorDeviceClass.TIMESTAMP
    _attr_icon = "mdi:clock-check-outline"

    def __init__(self, coordinator: IBagsCoordinator) -> None:
        super().__init__(coordinator, "last_seen")

    @property
    def native_value(self):
        return (self.coordinator.data or {}).get("last_seen")
