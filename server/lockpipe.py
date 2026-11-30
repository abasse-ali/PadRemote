"""Liaison avec le service PadRemoteLock : clavier et souris sur l'écran de verrouillage.

Quand la session Windows est verrouillée, une application ordinaire ne peut plus envoyer
de touches. Les événements sont alors confiés au service (voir server/lock/PadRemoteLock.cs).
"""
import ctypes
import struct
import time
from ctypes import wintypes

PIPE = r"\\.\pipe\PadRemoteLock"
GENERIC_WRITE = 0x40000000
OPEN_EXISTING = 3
WTS_CURRENT_SESSION = 0xFFFFFFFF
WTS_SESSION_INFO_EX = 25
INVALID_HANDLE = ctypes.c_void_p(-1).value

kernel32 = ctypes.WinDLL("kernel32", use_last_error=True)
wtsapi32 = ctypes.WinDLL("wtsapi32", use_last_error=True)

kernel32.CreateFileW.argtypes = (wintypes.LPCWSTR, wintypes.DWORD, wintypes.DWORD, ctypes.c_void_p,
                                 wintypes.DWORD, wintypes.DWORD, wintypes.HANDLE)
kernel32.CreateFileW.restype = wintypes.HANDLE
kernel32.WriteFile.argtypes = (wintypes.HANDLE, ctypes.c_char_p, wintypes.DWORD,
                               ctypes.POINTER(wintypes.DWORD), ctypes.c_void_p)
kernel32.WriteFile.restype = wintypes.BOOL
kernel32.CloseHandle.argtypes = (wintypes.HANDLE,)
wtsapi32.WTSQuerySessionInformationW.argtypes = (wintypes.HANDLE, wintypes.DWORD, ctypes.c_int,
                                                 ctypes.POINTER(ctypes.c_void_p), ctypes.POINTER(wintypes.DWORD))
wtsapi32.WTSQuerySessionInformationW.restype = wintypes.BOOL
wtsapi32.WTSFreeMemory.argtypes = (ctypes.c_void_p,)

_cache = [0.0, False]
_handle = None
on_missing = None  # appelé une fois si le service n'est pas installé
on_change = None  # appelé avec True/False quand la session se verrouille / se déverrouille


def session_locked():
    """True si la session Windows est verrouillée (résultat gardé 250 ms)."""
    now = time.monotonic()
    if now - _cache[0] < 0.25:
        return _cache[1]
    locked = False
    buf = ctypes.c_void_p()
    size = wintypes.DWORD()
    if wtsapi32.WTSQuerySessionInformationW(None, WTS_CURRENT_SESSION, WTS_SESSION_INFO_EX,
                                            ctypes.byref(buf), ctypes.byref(size)):
        try:
            if size.value >= 20:
                raw = ctypes.string_at(buf, 20)
                level = struct.unpack_from("<I", raw, 0)[0]
                flags = struct.unpack_from("<i", raw, 16)[0]  # SessionFlags
                locked = level == 1 and flags == 0  # WTS_SESSIONSTATE_LOCK
        finally:
            wtsapi32.WTSFreeMemory(buf)
    changed = _cache[0] != 0.0 and locked != _cache[1]
    _cache[0], _cache[1] = now, locked
    if changed and on_change:
        on_change(locked)
    return locked


def _close():
    global _handle
    if _handle is not None:
        kernel32.CloseHandle(_handle)
        _handle = None


def send(raw):
    """Envoie des événements INPUT bruts au service. Renvoie False s'il est absent."""
    global _handle, on_missing
    frame = struct.pack("<I", len(raw)) + raw
    for _ in range(2):
        if _handle is None:
            h = kernel32.CreateFileW(PIPE, GENERIC_WRITE, 0, None, OPEN_EXISTING, 0, None)
            if not h or h == INVALID_HANDLE:
                if on_missing:
                    callback, on_missing = on_missing, None
                    callback()
                return False
            _handle = h
        written = wintypes.DWORD()
        if kernel32.WriteFile(_handle, frame, len(frame), ctypes.byref(written), None) and written.value == len(frame):
            return True
        _close()
    return False
