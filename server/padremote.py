"""PadRemote - serveur PC (Bluetooth).

L'app iPhone se comporte comme un périphérique Bluetooth Low Energy : ce serveur la trouve,
s'y connecte et exécute ce qu'elle envoie (souris, clavier, médias, manette Xbox virtuelle).
Dépendance : bleak (pip install bleak). Manette : pilote ViGEmBus.
"""
import argparse
import asyncio
import json
import os
import re
import secrets
import socket
import struct
import subprocess
import sys
import threading
import time
from pathlib import Path

APP_DIR = Path(__file__).resolve().parent
CONFIG_PATH = APP_DIR / "config.json"
LOG_PATH = APP_DIR / "padremote.log"
VERSION = "2.0"

# pythonw.exe (démarrage automatique) n'a pas de console : on écrit dans un fichier.
if sys.stdout is None or sys.stderr is None:
    _log_file = open(LOG_PATH, "a", encoding="utf-8", buffering=1)
    sys.stdout = sys.stderr = _log_file
else:
    try:
        sys.stdout.reconfigure(errors="replace")
    except AttributeError:
        pass

import gamepad  # noqa: E402  (après la redirection des sorties)
import wininput  # noqa: E402

try:
    from bleak import BleakClient, BleakScanner
    from bleak.exc import BleakError
except ImportError:  # module absent : message clair au démarrage
    BleakClient = BleakScanner = None

    class BleakError(Exception):
        pass

# Service Bluetooth de l'app (identique côté iPhone)
SERVICE_UUID = "7a1e0001-5d2c-4b8f-9e3a-2c9f0b6d1a01"
TX_UUID = "7a1e0002-5d2c-4b8f-9e3a-2c9f0b6d1a01"  # iPhone -> PC (notifications)
RX_UUID = "7a1e0003-5d2c-4b8f-9e3a-2c9f0b6d1a01"  # PC -> iPhone (écritures)

# Messages iPhone -> PC : [type][données]
M_MOVE, M_SCROLL, M_CLICK, M_BDOWN, M_BUP, M_ZOOM = 0x01, 0x02, 0x03, 0x04, 0x05, 0x06
M_KEY, M_KDOWN, M_KUP, M_TEXT, M_POWER, M_URL = 0x07, 0x08, 0x09, 0x0A, 0x0B, 0x0C
M_PAD, M_PAD_ON, M_PAD_OFF = 0x10, 0x11, 0x12
M_AUTH_PIN, M_AUTH_TOKEN, M_PING = 0x20, 0x21, 0x30
# Messages PC -> iPhone : [type][drapeaux : bit0 = suite][données]
R_HELLO, R_AUTH_OK, R_AUTH_FAIL, R_RUMBLE, R_INFO, R_PONG, R_PCINFO = 0x81, 0x82, 0x83, 0x84, 0x85, 0x86, 0x87

BUTTONS = {0: "l", 1: "r", 2: "m"}
MOD_BITS = ((1, "ctrl"), (2, "alt"), (4, "shift"), (8, "win"))

CONFIG = {}
HOSTNAME = socket.gethostname()
WOL_MACS = []  # adresses MAC pour « Allumer le PC » (Ethernet en premier)
_pin_failures = []
_blocked_until = 0.0


def log(msg):
    print(time.strftime("[%H:%M:%S] ") + msg, flush=True)


# --------------------------------------------------------------------- config

def save_config():
    CONFIG_PATH.write_text(json.dumps(CONFIG, indent=2, ensure_ascii=False), "utf-8")


def load_config(new_pin=False):
    cfg = {"pin": "", "allow_power": True, "tokens": {}}
    try:
        cfg.update(json.loads(CONFIG_PATH.read_text("utf-8")))
    except FileNotFoundError:
        pass
    except ValueError:
        log("config.json illisible : valeurs par défaut utilisées.")
    cfg.pop("port", None)  # ancienne version Wi-Fi
    cfg["pin"] = str(cfg.get("pin") or "")
    if not isinstance(cfg.get("tokens"), dict):
        cfg["tokens"] = {}
    if new_pin or not re.fullmatch(r"\d{4,8}", cfg["pin"]):
        cfg["pin"] = f"{secrets.randbelow(10 ** 6):06d}"
        cfg["tokens"] = {}  # nouveau PIN : les iPhone doivent être réappairés
    return cfg


# ------------------------------------------------- infos pour « Allumer le PC »

def lan_ips():
    ips = []
    try:
        s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
        s.connect(("8.8.8.8", 80))  # aucun paquet envoyé
        ips.append(s.getsockname()[0])
        s.close()
    except OSError:
        pass
    try:
        for ip in socket.gethostbyname_ex(HOSTNAME)[2]:
            if ip not in ips and not ip.startswith(("127.", "169.254.")):
                ips.append(ip)
    except OSError:
        pass
    return ips


def detect_wol_macs():
    script = (
        "[Console]::OutputEncoding = [Text.Encoding]::UTF8; "
        "Get-NetAdapter -Physical | Where-Object { $_.MacAddress } | "
        "Select-Object InterfaceDescription, MacAddress, PhysicalMediaType | ConvertTo-Json -Compress"
    )
    try:
        out = subprocess.run(
            ["powershell", "-NoProfile", "-NonInteractive", "-Command", script],
            capture_output=True, encoding="utf-8", errors="replace", timeout=30,
            creationflags=0x08000000,  # CREATE_NO_WINDOW
        ).stdout
        data = json.loads(out or "[]")
    except (OSError, ValueError, subprocess.SubprocessError):
        return []
    if isinstance(data, dict):
        data = [data]
    wired, wifi = [], []
    for adapter in data if isinstance(data, list) else []:
        desc = str(adapter.get("InterfaceDescription", ""))
        mac = str(adapter.get("MacAddress", "")).replace("-", ":").upper()
        if not re.fullmatch(r"([0-9A-F]{2}:){5}[0-9A-F]{2}", mac):
            continue
        if re.search(r"apple|ndis|bluetooth|virtual|vpn|tap-|hyper-v|vmware|virtualbox", desc, re.I):
            continue
        (wifi if "802.11" in str(adapter.get("PhysicalMediaType", "")) else wired).append(mac)
    return wired + wifi


def _load_wol_macs():
    WOL_MACS[:] = detect_wol_macs()


def open_url(u):
    if re.match(r"^https?://\S+$", u, re.I) and len(u) < 4096:
        os.startfile(u)
        return True
    return False


# -------------------------------------------------------------------- session

def request_fast_link(client):
    """Demande à Windows un intervalle de connexion court (latence minimale pour la souris)."""
    try:
        from winrt.windows.devices.bluetooth import BluetoothLEPreferredConnectionParameters as Params

        device = getattr(getattr(client, "_backend", None), "_requester", None)
        if device is not None:
            return device.request_preferred_connection_parameters(Params.throughput_optimized)
    except Exception:
        pass
    return None


class Session:
    """Une connexion Bluetooth avec un iPhone."""

    def __init__(self, client, loop):
        self.client = client
        self.loop = loop
        self.authed = False
        self.ctrl = wininput.Controller()
        self.pad = None
        self.text_buf = bytearray()
        self.url_buf = bytearray()
        self.last_rumble = (0, 0)
        self.fast_link = None  # à garder en vie : sinon Windows annule la demande
        self.writes = asyncio.Queue()
        self.writer = loop.create_task(self._write_loop())

    # ------------------------------------------------------------- envoi
    async def _write_loop(self):
        while True:
            data = await self.writes.get()
            try:
                await self.client.write_gatt_char(RX_UUID, data, response=True)
            except (BleakError, OSError, asyncio.TimeoutError) as e:
                log(f"Envoi Bluetooth impossible : {e}")

    def send(self, mtype, payload=b""):
        try:
            mtu = int(self.client.mtu_size or 23)
        except Exception:
            mtu = 23
        size = max(18, mtu - 5)
        chunks = [payload[i:i + size] for i in range(0, len(payload), size)] or [b""]
        for i, chunk in enumerate(chunks):
            more = 1 if i < len(chunks) - 1 else 0
            self.writes.put_nowait(bytes([mtype, more]) + bytes(chunk))

    def info(self, text):
        self.send(R_INFO, text.encode("utf-8"))

    def close(self):
        self.writer.cancel()
        self.pad_off()
        self.ctrl.release_all()

    # --------------------------------------------------------- réception
    def on_notify(self, _char, data):
        if not data:
            return
        try:
            self.handle(bytes(data))
        except (ValueError, IndexError, struct.error, UnicodeDecodeError, OSError) as e:
            log(f"Message ignoré ({data[0]:#04x}) : {e}")

    def handle(self, d):
        t = d[0]
        if t == M_PING:
            self.send(R_PONG, d[1:9])
            return
        if t == M_AUTH_PIN:
            self.auth_pin(d[1:].decode("ascii", "replace"))
            return
        if t == M_AUTH_TOKEN:
            self.auth_token(d[1:17])
            return
        if not self.authed:
            return
        c = self.ctrl
        if t == M_MOVE:
            dx, dy = struct.unpack_from("<hh", d, 1)
            c.move(dx / 16, dy / 16)
        elif t == M_SCROLL:
            v, h = struct.unpack_from("<hh", d, 1)
            c.scroll(v, h)
        elif t == M_CLICK:
            c.click(BUTTONS.get(d[1], "l"))
        elif t == M_BDOWN:
            c.button(BUTTONS.get(d[1], "l"), True)
        elif t == M_BUP:
            c.button(BUTTONS.get(d[1], "l"), False)
        elif t == M_ZOOM:
            n = struct.unpack_from("<b", d, 1)[0]
            if n:
                c.zoom(max(-10, min(10, n)))
        elif t == M_KEY:
            count, mask = d[1], d[2]
            mods = [name for bit, name in MOD_BITS if mask & bit]
            c.key(d[3:].decode("utf-8"), mods, max(1, min(100, count)))
        elif t == M_KDOWN:
            c.key_down(d[1:].decode("utf-8"))
        elif t == M_KUP:
            c.key_up(d[1:].decode("utf-8"))
        elif t == M_TEXT:
            self.text_buf += d[2:]
            if len(self.text_buf) > 65536:
                self.text_buf.clear()
            elif not d[1] & 1:
                c.text(self.text_buf.decode("utf-8", "replace"))
                self.text_buf.clear()
        elif t == M_URL:
            self.url_buf += d[2:]
            if len(self.url_buf) > 8192:
                self.url_buf.clear()
            elif not d[1] & 1:
                ok = open_url(self.url_buf.decode("utf-8", "replace"))
                self.url_buf.clear()
                self.info("Page ouverte sur le PC." if ok else "Adresse invalide.")
        elif t == M_POWER:
            self.power(d[1:].decode("ascii", "replace"))
        elif t == M_PAD:
            if self.pad:
                self.pad.set_state(*struct.unpack_from("<HBBhhhh", d, 1))
        elif t == M_PAD_ON:
            self.pad_on()
        elif t == M_PAD_OFF:
            self.pad_off()

    # ------------------------------------------------------ authentification
    def auth_pin(self, pin):
        global _blocked_until
        now = time.time()
        if now < _blocked_until:
            self.send(R_AUTH_FAIL, b"\x02")
            return
        if secrets.compare_digest(pin.encode(), CONFIG["pin"].encode()):
            token = secrets.token_bytes(16)
            CONFIG["tokens"][token.hex()] = {"appairé": time.strftime("%Y-%m-%d %H:%M")}
            save_config()
            log("Nouvel iPhone appairé.")
            self.accept(token)
            return
        _pin_failures[:] = [x for x in _pin_failures if now - x < 60] + [now]
        if len(_pin_failures) >= 5:
            _blocked_until = now + 60
            _pin_failures.clear()
            log("Trop d'essais de PIN : appairage bloqué 60 s.")
        else:
            log("Code PIN refusé.")
        self.send(R_AUTH_FAIL, b"\x01")

    def auth_token(self, token):
        if len(token) == 16 and token.hex() in CONFIG["tokens"]:
            self.accept(token)
        else:
            self.send(R_AUTH_FAIL, b"\x03")  # inconnu : l'iPhone redemande le PIN

    def accept(self, token):
        if not self.authed:
            log("iPhone connecté.")
        self.authed = True
        self.send(R_AUTH_OK, token)
        info = {
            "name": HOSTNAME, "v": VERSION,
            "power": bool(CONFIG.get("allow_power", True)),
            "gamepad": gamepad.available(),
            "macs": list(WOL_MACS), "ips": lan_ips(),
        }
        self.send(R_PCINFO, json.dumps(info).encode("utf-8"))

    # ------------------------------------------------------------- actions
    def power(self, action):
        if not CONFIG.get("allow_power", True):
            self.info("Actions d'alimentation désactivées sur le PC.")
            return
        if action in wininput.POWER_ACTIONS:
            log(f"Alimentation : {action}")
            self.info("Commande envoyée au PC.")
            self.loop.call_later(
                0.6, lambda: threading.Thread(target=wininput.power, args=(action,), daemon=True).start()
            )

    def pad_on(self):
        if self.pad:
            return
        try:
            self.pad = gamepad.VirtualPad(self.on_rumble)
            log("Manette Xbox virtuelle branchée.")
        except gamepad.Unavailable as e:
            self.info(str(e))

    def pad_off(self):
        if self.pad:
            self.pad.close()
            self.pad = None
            log("Manette Xbox virtuelle débranchée.")

    def on_rumble(self, large, small):  # appelé par le pilote, sur un autre fil
        self.loop.call_soon_threadsafe(self._rumble, large, small)

    def _rumble(self, large, small):
        if (large, small) != self.last_rumble:
            self.last_rumble = (large, small)
            self.send(R_RUMBLE, bytes([large & 0xFF, small & 0xFF]))


async def run_session(device):
    loop = asyncio.get_running_loop()
    gone = asyncio.Event()
    client = BleakClient(
        device,
        disconnected_callback=lambda _c: loop.call_soon_threadsafe(gone.set),
        services=[SERVICE_UUID],
        timeout=20,
        winrt={"use_cached_services": False},
    )
    label = device.name or "iPhone"
    try:
        await client.connect()
    except (BleakError, asyncio.TimeoutError, OSError) as e:
        log(f"Connexion à {label} impossible : {e}")
        return "error"
    session = Session(client, loop)
    session.fast_link = request_fast_link(client)
    try:
        await client.start_notify(TX_UUID, session.on_notify)
        session.send(R_HELLO, HOSTNAME.encode("utf-8")[:60])
        log(f"Lien Bluetooth établi avec {label} : authentification…")
        deadline = loop.time() + 180
        while not gone.is_set():
            try:
                await asyncio.wait_for(gone.wait(), 1.0)
            except asyncio.TimeoutError:
                pass
            if not session.authed and loop.time() > deadline:
                log("Aucune authentification : déconnexion.")
                return "unauthenticated"
        log("iPhone déconnecté.")
        return "ok"
    except (BleakError, OSError) as e:
        log(f"Erreur Bluetooth : {e}")
        return "error"
    finally:
        session.close()
        if session.fast_link is not None:
            try:
                session.fast_link.close()
            except Exception:
                pass
        try:
            await client.disconnect()
        except Exception:
            pass


def _quiet_exceptions(loop, context):
    if isinstance(context.get("exception"), (ConnectionResetError, ConnectionAbortedError)):
        return
    loop.default_exception_handler(context)


async def main_loop():
    asyncio.get_running_loop().set_exception_handler(_quiet_exceptions)
    threading.Thread(target=_load_wol_macs, name="wol", daemon=True).start()
    pad_ok = gamepad.available()
    print()
    print("  PadRemote " + VERSION + " - télécommande iPhone par Bluetooth")
    print("  " + "-" * 52)
    print(f"  PC : {HOSTNAME}")
    print(f"  Code PIN d'appairage : {CONFIG['pin']}")
    print("  Ouvrez l'app PadRemote sur l'iPhone, près du PC (Bluetooth activé).")
    print("  Manette Xbox : " + ("prête" if pad_ok else "pilote ViGEmBus absent (manette désactivée)"))
    print("  Laissez cette fenêtre ouverte. Ctrl+C pour arrêter.")
    print()
    backoff = {}
    announced = False
    while True:
        if not announced:
            log("Recherche de l'iPhone…")
            announced = True
        now = time.time()

        def wanted(dev, adv):
            uuids = [u.lower() for u in (adv.service_uuids or [])]
            return SERVICE_UUID in uuids and backoff.get(dev.address, 0) < now

        try:
            device = await BleakScanner.find_device_by_filter(wanted, timeout=8.0, service_uuids=[SERVICE_UUID])
        except (BleakError, OSError) as e:
            log(f"Bluetooth indisponible ({e}). Vérifiez qu'il est activé. Nouvel essai dans 10 s.")
            await asyncio.sleep(10)
            continue
        if device is None:
            continue
        announced = False
        outcome = await run_session(device)
        backoff[device.address] = time.time() + (30 if outcome == "unauthenticated" else 2)
        await asyncio.sleep(0.5)


def main():
    global CONFIG
    ap = argparse.ArgumentParser(description="PadRemote - serveur PC (Bluetooth)")
    ap.add_argument("--new-pin", action="store_true", help="nouveau code PIN (les iPhone devront être réappairés)")
    ap.add_argument("--no-browser", action="store_true", help=argparse.SUPPRESS)  # compatibilité
    args = ap.parse_args()

    CONFIG = load_config(args.new_pin)
    save_config()
    if BleakScanner is None:
        log("Module Bluetooth « bleak » manquant : lancez Installer.bat (ou : pip install bleak).")
        return 1
    try:
        asyncio.run(main_loop())
    except KeyboardInterrupt:
        log("Arrêt.")
    return 0


if __name__ == "__main__":
    sys.exit(main() or 0)
