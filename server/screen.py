"""« Éteindre l'écran » sans mettre le PC en veille.

Sur les PC à veille moderne (la plupart des portables récents), éteindre vraiment l'écran met
le PC en veille : Windows suspend alors PadRemote et l'iPhone ne peut plus le rallumer.
À la place : écran noir sur tout l'affichage + luminosité au minimum + PC maintenu éveillé.
La moindre action (iPhone, souris, clavier du PC) rallume l'écran. Au-delà d'une heure, le PC
reprend son comportement normal (mise en veille possible).
"""
import ctypes
import subprocess
import threading
import time
from ctypes import wintypes

user32 = ctypes.WinDLL("user32", use_last_error=True)
kernel32 = ctypes.WinDLL("kernel32", use_last_error=True)
gdi32 = ctypes.WinDLL("gdi32", use_last_error=True)

LRESULT = ctypes.c_ssize_t
WNDPROC = ctypes.WINFUNCTYPE(LRESULT, wintypes.HWND, wintypes.UINT, wintypes.WPARAM, wintypes.LPARAM)

ES_CONTINUOUS, ES_SYSTEM_REQUIRED, ES_DISPLAY_REQUIRED = 0x80000000, 0x1, 0x2
WS_POPUP, WS_VISIBLE = 0x80000000, 0x10000000
WS_EX_TOPMOST, WS_EX_TOOLWINDOW = 0x8, 0x80
WM_SETCURSOR = 0x0020
PM_REMOVE = 0x1
BLACK_BRUSH = 4
MAX_DURATION = 3600  # secondes


class WNDCLASSW(ctypes.Structure):
    _fields_ = (
        ("style", wintypes.UINT), ("lpfnWndProc", WNDPROC), ("cbClsExtra", ctypes.c_int),
        ("cbWndExtra", ctypes.c_int), ("hInstance", wintypes.HINSTANCE), ("hIcon", wintypes.HICON),
        ("hCursor", wintypes.HANDLE), ("hbrBackground", wintypes.HBRUSH),
        ("lpszMenuName", wintypes.LPCWSTR), ("lpszClassName", wintypes.LPCWSTR),
    )


class LASTINPUTINFO(ctypes.Structure):
    _fields_ = (("cbSize", wintypes.UINT), ("dwTime", wintypes.DWORD))


user32.DefWindowProcW.argtypes = (wintypes.HWND, wintypes.UINT, wintypes.WPARAM, wintypes.LPARAM)
user32.DefWindowProcW.restype = LRESULT
user32.RegisterClassW.argtypes = (ctypes.POINTER(WNDCLASSW),)
user32.CreateWindowExW.argtypes = (wintypes.DWORD, wintypes.LPCWSTR, wintypes.LPCWSTR, wintypes.DWORD,
                                   ctypes.c_int, ctypes.c_int, ctypes.c_int, ctypes.c_int, wintypes.HWND,
                                   wintypes.HMENU, wintypes.HINSTANCE, wintypes.LPVOID)
user32.CreateWindowExW.restype = wintypes.HWND
user32.DestroyWindow.argtypes = (wintypes.HWND,)
user32.SetForegroundWindow.argtypes = (wintypes.HWND,)
user32.SetCursor.argtypes = (wintypes.HANDLE,)
user32.PeekMessageW.argtypes = (ctypes.POINTER(wintypes.MSG), wintypes.HWND, wintypes.UINT, wintypes.UINT,
                                wintypes.UINT)
user32.TranslateMessage.argtypes = (ctypes.POINTER(wintypes.MSG),)
user32.DispatchMessageW.argtypes = (ctypes.POINTER(wintypes.MSG),)
user32.GetLastInputInfo.argtypes = (ctypes.POINTER(LASTINPUTINFO),)
gdi32.GetStockObject.restype = wintypes.HGDIOBJ
kernel32.GetModuleHandleW.restype = wintypes.HMODULE
kernel32.SetThreadExecutionState.argtypes = (wintypes.DWORD,)


def _last_input():
    info = LASTINPUTINFO()
    info.cbSize = ctypes.sizeof(LASTINPUTINFO)
    user32.GetLastInputInfo(ctypes.byref(info))
    return info.dwTime


def _powershell(script):
    try:
        return subprocess.run(
            ["powershell", "-NoProfile", "-NonInteractive", "-Command", script],
            capture_output=True, text=True, timeout=15, creationflags=0x08000000,  # CREATE_NO_WINDOW
        ).stdout.strip()
    except (OSError, subprocess.SubprocessError):
        return ""


def _get_brightness():
    out = _powershell("(Get-CimInstance -Namespace root/WMI -ClassName WmiMonitorBrightness "
                      "-ErrorAction Stop | Select-Object -First 1).CurrentBrightness")
    return int(out) if out.isdigit() else None


def _set_brightness(level):
    _powershell("Get-CimInstance -Namespace root/WMI -ClassName WmiMonitorBrightnessMethods -ErrorAction Stop | "
                f"Invoke-CimMethod -MethodName WmiSetBrightness -Arguments @{{Timeout=1; Brightness={int(level)}}}")


class Blackout:
    """Écran noir tant que personne ne touche à rien."""

    def __init__(self, log=print):
        self.log = log
        self.active = False
        self._stop = threading.Event()
        self._proc_ref = WNDPROC(self._proc)
        self._class_ok = False

    def start(self):
        if self.active:
            return
        self.active = True
        self._stop.clear()
        threading.Thread(target=self._run, name="blackout", daemon=True).start()

    def stop(self):
        self._stop.set()

    def _proc(self, hwnd, msg, wparam, lparam):
        if msg == WM_SETCURSOR:
            user32.SetCursor(None)  # curseur caché sur l'écran noir
            return 1
        return user32.DefWindowProcW(hwnd, msg, wparam, lparam)

    def _run(self):
        hwnd = None
        brightness = None
        try:
            kernel32.SetThreadExecutionState(ES_CONTINUOUS | ES_SYSTEM_REQUIRED | ES_DISPLAY_REQUIRED)
            hinst = kernel32.GetModuleHandleW(None)
            if not self._class_ok:
                wc = WNDCLASSW()
                wc.lpfnWndProc = self._proc_ref
                wc.hInstance = hinst
                wc.hbrBackground = gdi32.GetStockObject(BLACK_BRUSH)
                wc.lpszClassName = "PadRemoteBlackout"
                user32.RegisterClassW(ctypes.byref(wc))
                self._class_ok = True
            # Une seule fenêtre noire qui couvre tous les écrans (bureau virtuel)
            x, y = user32.GetSystemMetrics(76), user32.GetSystemMetrics(77)
            w, h = user32.GetSystemMetrics(78), user32.GetSystemMetrics(79)
            hwnd = user32.CreateWindowExW(WS_EX_TOPMOST | WS_EX_TOOLWINDOW, "PadRemoteBlackout", "PadRemote",
                                          WS_POPUP | WS_VISIBLE, x, y, w, h, None, None, hinst, None)
            user32.SetForegroundWindow(hwnd)
            brightness = _get_brightness()
            if brightness is not None:
                _set_brightness(0)
            self.log("Écran éteint (écran noir, PC toujours joignable par l'iPhone).")
            baseline = _last_input()
            started = time.monotonic()
            msg = wintypes.MSG()
            while not self._stop.is_set():
                while user32.PeekMessageW(ctypes.byref(msg), None, 0, 0, PM_REMOVE):
                    user32.TranslateMessage(ctypes.byref(msg))
                    user32.DispatchMessageW(ctypes.byref(msg))
                if _last_input() != baseline or time.monotonic() - started > MAX_DURATION:
                    break
                time.sleep(0.1)
        finally:
            if hwnd:
                user32.DestroyWindow(hwnd)
            if brightness is not None:
                _set_brightness(brightness)
            kernel32.SetThreadExecutionState(ES_CONTINUOUS)
            self.active = False
            self.log("Écran rallumé.")
