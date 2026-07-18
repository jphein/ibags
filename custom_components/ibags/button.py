"""Buttons: find (beep), stop ringing, and read battery."""
from __future__ import annotations

from homeassistant.components.button import ButtonEntity
from homeassistant.config_entries import ConfigEntry
from homeassistant.const import EntityCategory
from homeassistant.core import HomeAssistant
from homeassistant.exceptions import HomeAssistantError
from homeassistant.helpers.entity_platform import AddEntitiesCallback

from .const import DOMAIN
from .coordinator import IBagsCoordinator
from .entity import IBagsEntity


async def async_setup_entry(
    hass: HomeAssistant, entry: ConfigEntry, async_add_entities: AddEntitiesCallback
) -> None:
    coordinator: IBagsCoordinator = hass.data[DOMAIN][entry.entry_id]
    async_add_entities([
        IBagsFindButton(coordinator),
        IBagsStopButton(coordinator),
        IBagsReadBatteryButton(coordinator),
    ])


class IBagsFindButton(IBagsEntity, ButtonEntity):
    _attr_name = "Find"
    _attr_icon = "mdi:bell-ring"

    def __init__(self, coordinator: IBagsCoordinator) -> None:
        super().__init__(coordinator, "find")

    async def async_press(self) -> None:
        try:
            await self.coordinator.async_find()
        except Exception as err:  # noqa: BLE001 — surface BLE errors in the UI
            raise HomeAssistantError(f"Find failed: {err}") from err


class IBagsStopButton(IBagsEntity, ButtonEntity):
    _attr_name = "Stop ringing"
    _attr_icon = "mdi:bell-off"

    def __init__(self, coordinator: IBagsCoordinator) -> None:
        super().__init__(coordinator, "stop")

    async def async_press(self) -> None:
        try:
            await self.coordinator.async_stop_ringing()
        except Exception as err:  # noqa: BLE001
            raise HomeAssistantError(f"Stop failed: {err}") from err


class IBagsReadBatteryButton(IBagsEntity, ButtonEntity):
    """Silent connect → read 180F/2A19 → release. Never beeps the tag."""

    _attr_name = "Read battery"
    _attr_icon = "mdi:battery-sync"
    _attr_entity_category = EntityCategory.DIAGNOSTIC

    def __init__(self, coordinator: IBagsCoordinator) -> None:
        super().__init__(coordinator, "read_battery")

    async def async_press(self) -> None:
        try:
            await self.coordinator.async_read_battery()
        except Exception as err:  # noqa: BLE001
            raise HomeAssistantError(f"Battery read failed: {err}") from err
