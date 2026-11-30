"""Manette Xbox 360 virtuelle : Windows et les jeux la voient comme une vraie manette.

Utilise le pilote ViGEmBus (Nefarius) via ViGEmClient.dll (dossier vigem/, licence MIT).
"""
import ctypes
from ctypes import c_ubyte, c_uint, c_ushort, c_short, c_void_p
from pathlib import Path

DLL_PATH = Path(__file__).resolve().parent / "vigem" / "ViGEmClient.dll"
VIGEM_ERROR_NONE = 0x20000000

MISSING_MESSAGE = (
    "Manette indisponible : le pilote ViGEmBus n'est pas installé sur le PC "
    "(https://github.com/nefarius/ViGEmBus/releases)."
)


class Unavailable(Exception):
    pass


class XUSB_REPORT(ctypes.Structure):
    _fields_ = (
        ("wButtons", c_ushort),
        ("bLeftTrigger", c_ubyte),
        ("bRightTrigger", c_ubyte),
        ("sThumbLX", c_short),
        ("sThumbLY", c_short),
        ("sThumbRX", c_short),
        ("sThumbRY", c_short),
    )


# void callback(client, target, large_motor, small_motor, led_number, user_data)
NOTIFICATION = ctypes.CFUNCTYPE(None, c_void_p, c_void_p, c_ubyte, c_ubyte, c_ubyte, c_void_p)

_api = None
_client = None
_error = None


def _connect():
    """Charge la DLL et se connecte au bus une seule fois. Renvoie True si la manette est utilisable."""
    global _api, _client, _error
    if _client is not None:
        return True
    if _error is not None:
        return False
    try:
        api = ctypes.CDLL(str(DLL_PATH))
        api.vigem_alloc.restype = c_void_p
        api.vigem_connect.argtypes = (c_void_p,)
        api.vigem_connect.restype = c_uint
        api.vigem_target_x360_alloc.restype = c_void_p
        api.vigem_target_add.argtypes = (c_void_p, c_void_p)
        api.vigem_target_add.restype = c_uint
        api.vigem_target_remove.argtypes = (c_void_p, c_void_p)
        api.vigem_target_remove.restype = c_uint
        api.vigem_target_free.argtypes = (c_void_p,)
        api.vigem_target_x360_update.argtypes = (c_void_p, c_void_p, XUSB_REPORT)
        api.vigem_target_x360_update.restype = c_uint
        api.vigem_target_x360_register_notification.argtypes = (c_void_p, c_void_p, NOTIFICATION, c_void_p)
        api.vigem_target_x360_register_notification.restype = c_uint
        api.vigem_target_x360_unregister_notification.argtypes = (c_void_p,)
        client = api.vigem_alloc()
        if not client:
            raise OSError("vigem_alloc a échoué")
        status = api.vigem_connect(client)
        if status != VIGEM_ERROR_NONE:
            raise OSError(f"bus ViGEm introuvable (code {status:#x})")
        _api, _client = api, client
        return True
    except OSError as e:
        _error = e
        return False


def available():
    return _connect()


class VirtualPad:
    """Une manette Xbox 360 branchée virtuellement tant que l'objet existe."""

    def __init__(self, on_rumble=None):
        if not _connect():
            raise Unavailable(MISSING_MESSAGE)
        self._target = _api.vigem_target_x360_alloc()
        status = _api.vigem_target_add(_client, self._target)
        if status != VIGEM_ERROR_NONE:
            _api.vigem_target_free(self._target)
            self._target = None
            raise Unavailable(f"Impossible de brancher la manette virtuelle (code {status:#x}).")
        self.report = XUSB_REPORT()
        self._on_rumble = on_rumble
        self._callback = NOTIFICATION(self._notify)  # référence gardée : sinon ramassée par le GC
        _api.vigem_target_x360_register_notification(_client, self._target, self._callback, None)

    def _notify(self, _client_ptr, _target_ptr, large, small, _led, _user):
        if self._on_rumble:
            try:
                self._on_rumble(int(large), int(small))
            except Exception:
                pass

    def set_state(self, buttons, lt, rt, lx, ly, rx, ry):
        if self._target is None:
            return
        r = self.report
        r.wButtons = buttons & 0xFFFF
        r.bLeftTrigger = lt
        r.bRightTrigger = rt
        r.sThumbLX = lx
        r.sThumbLY = ly
        r.sThumbRX = rx
        r.sThumbRY = ry
        _api.vigem_target_x360_update(_client, self._target, r)

    def close(self):
        if self._target is None:
            return
        try:
            self.set_state(0, 0, 0, 0, 0, 0, 0)
            _api.vigem_target_x360_unregister_notification(self._target)
            _api.vigem_target_remove(_client, self._target)
            _api.vigem_target_free(self._target)
        finally:
            self._target = None
