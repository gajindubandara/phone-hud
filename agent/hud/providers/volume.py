"""volume topic and setting the volume (AGENT §2.3): master volume of the default output device, through Core Audio.

Event-driven: a Core Audio callback wakes the topic when the volume or mute changes. A change of the default
device (e.g. headphones plugged in) has no callback here, so the regular 10 s reading checks the device id.
COM runs multithreaded (MTA), so the objects work from both pool threads.
"""

from __future__ import annotations

import sys
import threading
from typing import Any

sys.coinit_flags = 0  # COINIT_MULTITHREADED, read by comtypes when it is first imported

_lock = threading.Lock()


def _com():
    import comtypes

    comtypes.CoInitializeEx(comtypes.COINIT_MULTITHREADED)  # once per thread; cheap afterwards
    return comtypes


def _speakers():
    """The default output device with its volume control (~70 ms: only when the device changes)."""
    _com()
    from pycaw.utils import AudioUtilities

    return AudioUtilities.GetSpeakers()


_enum = None


def _default_id() -> str:
    """The default output device's id (~1 ms, with one enumerator kept)."""
    global _enum
    _com()
    from pycaw.constants import EDataFlow, ERole
    from pycaw.utils import AudioUtilities

    if _enum is None:
        _enum = AudioUtilities.GetDeviceEnumerator()
    return _enum.GetDefaultAudioEndpoint(EDataFlow.eRender.value, ERole.eMultimedia.value).GetId()


def _read(dev) -> dict[str, Any]:
    ev = dev.EndpointVolume
    return {"level": round(ev.GetMasterVolumeLevelScalar() * 100), "muted": bool(ev.GetMute()),
            "device": dev.FriendlyName or ""}


class VolumeSampler:
    wake: Any

    def open(self) -> None:
        from pycaw.callbacks import AudioEndpointVolumeCallback

        sampler = self

        class Callback(AudioEndpointVolumeCallback):
            def on_notify(self, *args, **kwargs):
                sampler.wake()

        self.callback = Callback()
        self.dev = None
        self._attach()

    def _attach(self) -> None:
        if self.dev is not None:
            try:
                self.dev.EndpointVolume.UnregisterControlChangeNotify(self.callback)
            except Exception:
                pass
        self.dev = _speakers()
        self.name = None
        self.dev.EndpointVolume.RegisterControlChangeNotify(self.callback)

    def sample(self) -> dict[str, Any]:
        _com()
        with _lock:
            if _default_id() != self.dev.id:  # default output device changed (headphones, …)
                self._attach()
            return self.state()

    def state(self) -> dict[str, Any]:
        ev = self.dev.EndpointVolume
        if self.name is None:
            self.name = self.dev.FriendlyName or ""
        return {"level": round(ev.GetMasterVolumeLevelScalar() * 100), "muted": bool(ev.GetMute()),
                "device": self.name}

    def close(self) -> None:
        _com()
        if self.dev is not None:
            try:
                self.dev.EndpointVolume.UnregisterControlChangeNotify(self.callback)
            except Exception:
                pass
        self.dev = self.callback = None


def set_volume(level: int | None = None, muted: bool | None = None) -> dict[str, Any]:
    """Blocking; run in the pool. Returns the new state."""
    with _lock:
        dev = _speakers()
        ev = dev.EndpointVolume
        if level is not None:
            ev.SetMasterVolumeLevelScalar(max(0, min(100, level)) / 100, None)
        if muted is not None:
            ev.SetMute(bool(muted), None)
        return _read(dev)
