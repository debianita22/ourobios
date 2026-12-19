#!/usr/bin/env python3
# qemu-update.py - la prova dell'aggiornamento con le capsule, in QEMU q35:
# vboot con due slot RW e RW_NVRAM come sul W541, il payload EDK2 con le
# patch del progetto (FmpDeviceSmmLib, capsule su disco, conferma dello
# slot, ritorno all'altro slot dal setup) e il codice comune di coreboot che
# scrive il flash (SMMSTORE). tools/build.sh update-test prepara quattro ROM
# per q35 (A, B, C, D, quattro versioni; D con lo schermo, per il setup), un
# payload DEBUG che si fida di una chiave di prova creata per la prova, le
# loro capsule, fatte come quelle delle release, e un'applicazione UEFI che
# si comporta da sistema operativo (tools/efi/slot-lock-test.c).
#
#   python3 tools/qemu-update.py [--out DIR] [--timeout S] --lock-test EFI
#                                [--keep-cache B-cache.cap] [--refused-store B-smmstore.cap]
#                                [--refused-slot B-slot.cap] A.cap B.cap C.cap D.cap
#
# Il flash parte dalla ROM della capsula A e resta lo stesso da un avvio
# all'altro. QEMU esce a ogni reset (-no-reboot) e riparte da spento, come
# dopo un ciclo di alimentazione. Una capsula va in \EFI\UpdateCapsule di
# una partizione di sistema EFI, con il bit "capsule su disco" di
# OsIndications, come la mette tools/update.py stage. In ordine:
#
#   1. ROM A: vboot avvia lo slot A
#   2. capsula B: il payload scrive lo slot B, che non gira, e RW_MRC_CACHE,
#      poi chiede a vboot di provare B per due avvii e riavvia. Restano la
#      parte RO, lo slot A e le variabili UEFI; la capsula sparisce dall'ESP,
#      il bit da OsIndications. FmpState (l'ultimo tentativo dell'ESRT,
#      sotto il FILE_GUID di FmpDxe, FMP_DXE_GUID): la versione di B,
#      riuscito
#   3. vboot avvia B e il payload lo conferma
#   4. capsula C: scritto lo slot A, che ora non gira; vboot avvia A (C)
#   5. capsula B, cioe' la release dell'altro slot (update.py rollback): con
#      la traccia del pflash di QEMU, nessun byte scritto negli slot; vboot
#      passa a B
#   6. capsula A, poi un byte dello slot A cambiato nel flash: vboot non lo
#      verifica, riavvia e torna a B, e segna A fallito
#   7. capsula A di nuovo, poi due avvii interrotti appena vboot sceglie A:
#      finiti i tentativi, vboot torna a B
#   8. capsula D nello slot A; avviato D, dal setup (Esc, System
#      Configuration, Firmware Update) "Go back to" la release di B,
#      confermato con Y: coreboot chiede a vboot di provare B per due avvii e
#      cancella RW_MRC_CACHE, il sistema riparte; nessuno slot scritto. vboot
#      prova B e il payload lo conferma
#   9. una voce di boot (slot-lock-test.efi, \EFI\BOOT\BOOTX64.EFI
#      dell'ESP) chiede l'altro slot come un boot loader, poi chiama
#      ExitBootServices() e lo chiede come un sistema operativo: coreboot
#      rifiuta le due volte, l'altro slot resta quello di prima; nella mappa
#      della memoria che vede il sistema operativo nessuna area riservata con
#      EFI_MEMORY_RUNTIME, libera tutta la memoria da 1 MiB a 1 GiB, il com
#      buffer di SMMSTORE, con la pagina degli argomenti, MMIO runtime e la
#      finestra ECAM della tabella MCFG memoria riservata (edk2/0052).
#      Con --lock-driver, poi, codice che non e' del firmware prima di ogni
#      voce di boot: la voce Driver0000, un driver dell'ESP
#      (slot-lock-driver.efi) che chiede l'altro slot appena parte. Il
#      payload arma i blocchi prima di caricarlo (edk2/0068), coreboot
#      rifiuta, l'altro slot resta quello di prima; e in un avvio chiesto
#      verso il setup (OsIndications, BOOT_TO_FW_UI) il payload non lo
#      carica, spegne la richiesta e apre il menu
#  10. RW_NVRAM pieno prima di una capsula: cancellato e riscritto
#      dall'inizio, la richiesta di provare il nuovo slot c'e'
#  11. corrente tolta a meta' della scrittura di uno slot (riempito prima
#      di 0x5A, cosi' la capsula ne riscrive ogni blocco): vboot resta sullo
#      slot di prima; la stessa capsula, preparata di nuovo, lo finisce
#  12. la capsula su una chiavetta USB invece che nell'ESP
#  13. con --refused-store, la capsula di B con SMMSTORE nel manifest oltre ai
#      due slot: il payload la rifiuta prima di scrivere, una regione che un
#      aggiornamento non scrive (PcdFmpDeviceSmmAllowedRegions, patch
#      edk2/0045). Con la traccia del pflash nessun byte scritto negli slot
#      o nella parte RO, RW_MRC_CACHE com'era, nessuna richiesta a vboot, la
#      variabile di prova ancora nello store, la capsula tolta; FmpState:
#      l'ultimo tentativo 0x1800 (immagine non valida), versione 0 (lo dice
#      il controllo dell'immagine, prima di SetImage). vboot prova ancora lo
#      slot A della capsula 12 (un tentativo rimasto): il payload lo conferma
#      prima degli aggiornamenti (patch edk2/0046), e vboot lo tiene anche se
#      dopo la capsula rifiutata si riavvia prima della conferma di sempre
#  14. con --refused-slot, la capsula di B con il solo RW_SECTION_A, lo slot
#      che gira, nel manifest: rifiutata allo stesso modo (un flash con i due
#      slot si aggiorna uno slot alla volta), l'ultimo tentativo 0x1800 con
#      la versione di B; l'ESRT dell'avvio dopo lo dice
#  15. con --keep-cache, la capsula di B con i soli due slot nel manifest,
#      come quelle del M920x (BOARD_CAPSULE_REGIONS): scritto lo slot B,
#      RW_MRC_CACHE com'era (pieno di 0x5A); vboot prova B
#  16. un avvio senza TPM: verstage non lo avvia, e la macchina arriva lo
#      stesso al payload, senza misure (patch 0199)
# Le ROM hanno il measured boot del M920x (TPM 2.0, banchi SHA-1 e SHA-256):
# a ogni avvio fino al 15 un TPM 2.0 di swtpm, con lo stato che resta da un
# avvio all'altro come quello di un TPM vero e un processo nuovo a ogni
# accensione; verstage lo deve avviare ("TPM: setup succeeded") e nessuna
# misura deve fallire, anche negli avvii che vboot interrompe o scarta.
# A ogni avvio fino al payload, l'ESRT che il payload stampa (build DEBUG):
# il firmware di sistema con la versione dello slot che gira, e l'ultimo
# tentativo.
#
# Solo D ha la grafica, per il setup (LvglPkg): in QEMU (TCG) la barra di
# avanzamento disegnata nel framebuffer rende cinque volte piu' lento l'avvio
# con una capsula, e il resto della grafica del payload lo prova
# tools/qemu-smoke.py. Nel setup la prova va avanti con i tasti e legge la
# seriale (le pagine che LvglPkg disegna, i messaggi della pagina Firmware
# Update), non lo schermo; la pagina e la conferma restano in DIR come
# schermate. Seriale di coreboot e del payload
# e un riassunto in DIR; il flash finale solo se la prova fallisce. Solo la
# libreria standard di Python, qemu-system-x86_64 e mtools (l'ESP).
import argparse
import importlib.util
import os
import re
import shutil
import struct
import subprocess
import sys
import tempfile
import time
import uuid

sys.dont_write_bytecode = True
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import update  # noqa: E402 (tools/update.py)


def load_smoke():
    """tools/qemu-smoke.py, per la macchina QEMU e il suo QMP."""
    spec = importlib.util.spec_from_file_location("qemu_smoke", os.path.join(HERE, "qemu-smoke.py"))
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod


smoke = load_smoke()
Fail = smoke.Fail

EFI_GLOBAL = uuid.UUID("8be4df61-93ca-11d2-aa0d-00e098032b8c").bytes_le
# Il FILE_GUID di FmpDxe (CONFIG_EDK2_CAPSULE_MAIN_FW_GUID dei defconfig, da
# cui il payload della prova prende le opzioni EDK2): FmpDxe ci tiene sotto le
# sue variabili (FmpState). Il GUID del firmware nell'ESRT, quello delle
# capsule, e' un altro: UPDATE_TEST_GUID di tools/build.sh, dalla tabella di
# coreboot
FMP_DXE_GUID = uuid.UUID("c9405485-0c3d-40b8-88bf-d2a07e5c3edd").bytes_le
# Una variabile di prova, mai usata dal firmware: scritta prima del primo
# aggiornamento, deve esserci ancora alla fine (le capsule non toccano SMMSTORE)
# La voce Driver0000 della prova: un driver dell'ESP, con un percorso di solo
# file (il boot manager collega i dischi e lo cerca in ogni file system).
# EFI_LOAD_OPTION (UEFI 2.10, 3.1.3): attributi (LOAD_OPTION_ACTIVE),
# lunghezza del percorso, descrizione, il percorso (un nodo file, 4.4, e la fine)
DRIVER_FILE = "DRIVER.EFI"
DRIVER_LINE = "ouroBIOS slot lock test: TRY_OTHER as a Driver option: "
EFI_OS_INDICATIONS_BOOT_TO_FW_UI = 1


def driver_option():
    path = ("\\EFI\\BOOT\\%s\0" % DRIVER_FILE).encode("utf-16-le")
    nodes = struct.pack("<BBH", 4, 4, 4 + len(path)) + path + struct.pack("<BBH", 0x7F, 0xFF, 4)
    return struct.pack("<IH", 1, len(nodes)) + "slot lock driver\0".encode("utf-16-le") + nodes


MARK_NAME = "OuroUpdateTest"
MARK_GUID = uuid.UUID("5e7c0a3d-41b2-4f6a-9c8e-2d1f0b7a6e94").bytes_le
MARK_DATA = b"ouroBIOS"
VAR_ADDED, VAR_DELETED = 0x3F, 0xFD
VAR_VALID = (0x3F, 0x3E)
NV_UNKNOWN, NV_TRYING, NV_SUCCESS, NV_FAILURE = 0, 1, 2, 3
SLOTS = "AB"
ROMS = "ABCD"
# il manifest di una capsula che lascia il training della RAM (il M920x)
KEEP_CACHE_REGIONS = ["RW_SECTION_A", "RW_SECTION_B"]
# i manifest di due capsule che il payload rifiuta (patch edk2/0045): una
# regione che un aggiornamento non scrive, lo slot che gira da solo
REFUSED_STORE_REGIONS = ["RW_SECTION_A", "RW_SECTION_B", "SMMSTORE"]
REFUSED_SLOT_REGIONS = ["RW_SECTION_A"]
# LAST_ATTEMPT_STATUS_SMMSTORE_INVALID_IMAGE di FmpDeviceSmmLib
INVALID_IMAGE = 0x1800
TAG_RE = r"ouroBIOS-v\d+\.\d+\.\d+(?:-rc\d+)?-mrc\+update-test-[A-Z]"

ESP_OFFSET = 1 << 20            # la partizione a 1 MiB, come la fanno gli installer
ESP_SECTORS = 65536             # 32 MiB: FAT16
MTOOLS_ENV = dict(os.environ, MTOOLS_SKIP_CHECK="1")


def run(cmd):
    r = subprocess.run(cmd, env=MTOOLS_ENV, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
    if r.returncode != 0:
        raise Fail("%s: %s" % (" ".join(cmd[:2]), r.stdout.strip()))
    return r.stdout


class Esp:
    """Un disco con una sola partizione, di sistema EFI (MBR, tipo 0xEF),
    FAT16 con \\EFI\\UpdateCapsule, dove tools/update.py mette le capsule, e
    \\EFI\\BOOT, dove un sistema operativo mette il suo avvio. Con usb, una
    chiavetta USB con una partizione FAT16 qualsiasi (tipo 0x0E), dove le
    capsule le mette chi aggiorna dal setup (patch edk2/0012)."""

    def __init__(self, path, usb=False):
        self.path, self.usb = path, usb
        part = path + ".part"
        run(["mformat", "-C", "-i", part, "-T", str(ESP_SECTORS), "-h", "64", "-s", "32",
             "-v", "USB" if usb else "ESP", "::"])
        run(["mmd", "-i", part, "::/EFI", "::/EFI/UpdateCapsule", "::/EFI/BOOT"])
        mbr = bytearray(512)
        mbr[446:462] = struct.pack("<B3sB3sII", 0, b"\xfe\xff\xff", 0x0E if usb else 0xEF, b"\xfe\xff\xff",
                                   ESP_OFFSET // 512, ESP_SECTORS)
        mbr[510:512] = b"\x55\xaa"
        with open(path, "wb") as f, open(part, "rb") as p:
            f.write(mbr)
            f.write(bytes(ESP_OFFSET - len(mbr)))
            shutil.copyfileobj(p, f)
        os.remove(part)

    def image(self):
        return "%s@@%d" % (self.path, ESP_OFFSET)

    def put(self, src, name):
        run(["mcopy", "-o", "-i", self.image(), src, "::/EFI/UpdateCapsule/" + name])

    def put_os(self, src):
        """src come \\EFI\\BOOT\\BOOTX64.EFI: il payload lo avvia dal disco."""
        run(["mcopy", "-o", "-i", self.image(), src, "::/EFI/BOOT/BOOTX64.EFI"])

    def del_os(self):
        run(["mdel", "-i", self.image(), "::/EFI/BOOT/BOOTX64.EFI"])

    def put_driver(self, src):
        """src come \\EFI\\BOOT\\DRIVER.EFI: il file della voce Driver0000."""
        run(["mcopy", "-o", "-i", self.image(), src, "::/EFI/BOOT/" + DRIVER_FILE])

    def del_driver(self):
        run(["mdel", "-i", self.image(), "::/EFI/BOOT/" + DRIVER_FILE])

    def files(self):
        out = run(["mdir", "-b", "-i", self.image(), "::/EFI/UpdateCapsule"])
        return [line.rsplit("/", 1)[-1] for line in out.split("\n") if line.strip()]

    def qemu_args(self):
        if self.usb:
            return ["-device", "qemu-xhci,id=xhci", "-drive", "file=%s,format=raw,if=none,id=usb" % self.path,
                    "-device", "usb-storage,bus=xhci.0,drive=usb"]
        return ["-drive", "file=%s,format=raw,if=none,id=esp" % self.path,
                "-device", "ide-hd,drive=esp,bus=ide.0"]


class Flash:
    """Il flash emulato, letto e scritto con QEMU spento."""

    def __init__(self, path):
        self.path = path
        self.areas = update.fmap_areas(self.data())
        need = ("WP_RO", "RW_SECTION_A", "RW_SECTION_B", "FW_MAIN_A", "FW_MAIN_B", "RW_NVRAM",
                "RW_MRC_CACHE", "SMMSTORE")
        if not self.areas or any(n not in self.areas for n in need):
            raise Fail("la ROM non ha la mappa della prova (%s)" % ", ".join(need))

    def data(self):
        with open(self.path, "rb") as f:
            return f.read()

    def region(self, name, data=None):
        off, size = self.areas[name]
        return (data if data is not None else self.data())[off:off + size]

    def write(self, off, data):
        with open(self.path, "r+b") as f:
            f.seek(off)
            f.write(data)

    def fill(self, name, byte):
        off, size = self.areas[name]
        self.write(off, bytes([byte]) * size)

    def nv(self):
        return update.nv_state(self.region("RW_NVRAM"))

    def store(self):
        region = self.region("SMMSTORE")
        found, info = update.var_store(region)
        return region, found, info

    def var(self, name, guid):
        region, found, _ = self.store()
        valid = [v for v in found if v["name"] == name and v["guid"] == guid and v["state"] in VAR_VALID]
        if not valid:
            return None
        v = valid[-1]
        return region[v["data"]:v["data"] + v["size"]]

    def set_var(self, name, guid, attrs, value):
        """Scrive una variabile nello store come il driver delle variabili:
        la nuova in fondo, le copie di prima cancellate."""
        soff = self.areas["SMMSTORE"][0]
        _, found, info = self.store()
        if not info["auth"]:
            raise Fail("SMMSTORE: lo store non e' quello autenticato del payload")
        name16 = (name + "\0").encode("utf-16-le")
        rec = struct.pack("<HBBIQ16sIII16s", 0x55AA, VAR_ADDED, 0, attrs, 0, bytes(16), 0,
                          len(name16), len(value), guid) + name16 + value
        if info["free"] < len(rec) + 4:
            raise Fail("SMMSTORE: niente spazio per %s" % name)
        self.write(soff + info["next"], rec)
        for v in found:
            if v["name"] == name and v["guid"] == guid and v["state"] in VAR_VALID:
                self.write(soff + v["off"] + 2, bytes([v["state"] & VAR_DELETED]))

    def del_var(self, name, guid):
        """Cancella una variabile come il driver delle variabili: lo stato
        delle sue copie valide."""
        soff = self.areas["SMMSTORE"][0]
        _, found, _ = self.store()
        for v in found:
            if v["name"] == name and v["guid"] == guid and v["state"] in VAR_VALID:
                self.write(soff + v["off"] + 2, bytes([v["state"] & VAR_DELETED]))

    def os_indications(self):
        raw = self.var("OsIndications", EFI_GLOBAL)
        return struct.unpack("<Q", raw)[0] if raw and len(raw) == 8 else 0

    def fmp_state(self, guid):
        """FmpState di FmpDxe (FMP_CONTROLLER_STATE): {version, lsv, status, attempt},
        None per i campi non validi."""
        raw = self.var("FmpState", guid)
        if raw is None or len(raw) < 20:
            return None
        flags = struct.unpack_from("<4B", raw)
        vals = struct.unpack_from("<4I", raw, 4)
        return {k: (v if f else None) for k, f, v in zip(("version", "lsv", "status", "attempt"), flags, vals)}


# Una riga dell'ESRT che EsrtFmpDxe stampa al ReadyToBoot (build DEBUG):
# GUID, tipo, versione, minima, flag, ultimo tentativo (versione, stato)
ESRT_ROW = re.compile(r"\| ([0-9A-F]{8}(?:-[0-9A-F]{4}){3}-[0-9A-F]{12}) \| (\S[^|]*?)\s*\|"
                      r" 0x\s*([0-9A-F]+) \| 0x\s*([0-9A-F]+) \| 0x\s*([0-9A-F]+) \| 0x\s*([0-9A-F]+)"
                      r" \| 0x\s*([0-9A-F]+) \|")
# L'avanzamento che il payload scrive sulla seriale mentre applica una
# capsula, in percento dell'immagine (FmpDeviceSmmLib)
PROGRESS_RE = re.compile(r"Update Progress - +(\d+)%")


def progress(text):
    """L'avanzamento piu' alto nella seriale, -1 se non c'e'."""
    return max((int(p) for p in PROGRESS_RE.findall(text)), default=-1)


TRACE_RE = re.compile(r"^(pflash_data_write(?:_block)?|pflash_write_block_erase) \S+ .*?offset:0x([0-9a-f]+)"
                      r"(?: size:(\d+)| bytes:0x([0-9a-f]+))", re.M)


def traced_writes(path, areas, names):
    """Dalla traccia del pflash di QEMU: quanti byte scritti o cancellati
    in ciascuna delle aree names, e quante righe di scrittura in tutto."""
    hits = dict.fromkeys(names, 0)
    total = 0
    with open(path, errors="replace") as f:
        for m in TRACE_RE.finditer(f.read()):
            total += 1
            off = int(m.group(2), 16)
            size = int(m.group(3)) if m.group(3) else int(m.group(4), 16)
            for n in names:
                a, s = areas[n]
                if off < a + s and off + size > a:
                    hits[n] += size
    return hits, total


class UpdateTest:
    # Il payload ha pubblicato l'ESRT (ReadyToBoot), il disco non ha un
    # sistema da avviare e il payload si e' fermato: nessuna scrittura del
    # flash in corso, si puo' spegnere. Fino a uefipayload_2608 f7cbaab0d5a2
    # aspettava un tasto dopo la prima voce fallita (il disco); da ebad826c3a44
    # scorre tutte le voci di BootOrder: la UEFI Shell del payload parte e
    # aspetta un comando: il suo prompt (dalla v1.6.2 la Shell di TianoCore,
    # edk2/0060: 5 s per startup.nsh, poi "Shell>"), o il banner che le dava
    # MrChromebox (4373c4738) nei payload di prima. Senza shell si
    # fermerebbe (DEBUG) con "[Bds] Unable to boot!"
    IDLE = ("Press any key to continue", "Shell> ", "Welcome to the UEFI Shell!", "[Bds] Unable to boot!")

    def idle(self, text):
        return any(m in text for m in self.IDLE)

    def __init__(self, caps, lock_test, out, timeout, keep_cache=None, refused_store=None, refused_slot=None,
                 lock_driver=None):
        self.paths, self.lock_test, self.out, self.timeout = caps, lock_test, out, timeout
        self.lock_driver = lock_driver
        self.keep_path, self.keep = keep_cache, None
        self.refused_paths = {"store": refused_store, "slot": refused_slot}
        self.refused = {}
        self.tmp = self.m = None
        self.usb = None
        self.steps = []
        self.swtpm = None
        self.measured = 0

    def setup(self):
        """Le capsule, il flash dalla ROM della capsula A, l'ESP."""
        self.caps = {}
        for key, path in zip(ROMS, self.paths):
            _, cap = update.load_capsule(path)
            if cap["regions"] != update.REGIONS:
                raise Fail("%s: la capsula scrive %s, non %s come quelle delle release"
                           % (path, cap["regions"], update.REGIONS))
            self.caps[key] = {"path": path, "cap": cap, "image": cap["image"]}
        if self.keep_path:
            # la ROM di B, il manifest senza RW_MRC_CACHE
            _, cap = update.load_capsule(self.keep_path)
            if cap["regions"] != KEEP_CACHE_REGIONS or cap["image"] != self.caps["B"]["image"] \
                    or cap["type_id"] != self.caps["B"]["cap"]["type_id"]:
                raise Fail("%s: non e' la capsula di B con le regioni %s (scrive %s)"
                           % (self.keep_path, KEEP_CACHE_REGIONS, cap["regions"]))
            self.keep = {"path": self.keep_path, "cap": cap}
        # la ROM di B con i manifest che il payload deve rifiutare
        for kind, regions in (("store", REFUSED_STORE_REGIONS), ("slot", REFUSED_SLOT_REGIONS)):
            path = self.refused_paths[kind]
            if not path:
                continue
            _, cap = update.load_capsule(path)
            if cap["regions"] != regions or cap["image"] != self.caps["B"]["image"] \
                    or cap["type_id"] != self.caps["B"]["cap"]["type_id"]:
                raise Fail("%s: non e' la capsula di B con le regioni %s (scrive %s)" % (path, regions, cap["regions"]))
            self.refused[kind] = {"path": path, "cap": cap}
        guids = {c["cap"]["type_id"] for c in self.caps.values()}
        if len(guids) != 1:
            raise Fail("le capsule non sono dello stesso firmware (GUID)")
        self.guid = guids.pop().bytes_le
        self.tmp = tempfile.mkdtemp(prefix="qemu-update-")
        rom = os.path.join(self.tmp, "start.rom")
        with open(rom, "wb") as f:
            f.write(self.caps["A"]["image"])
        self.m = smoke.Smoke(rom, self.out, self.timeout)
        self.flash = Flash(self.m.flash)
        for key, c in self.caps.items():
            if update.fmap_areas(c["image"]) != self.flash.areas:
                raise Fail("%s: un'altra mappa del flash" % c["path"])
            # il nome nel banner di coreboot (CONFIG_LOCALVERSION): dice quale
            # firmware gira, dalla romstage dello slot; ha versione e variante,
            # come quello di una release, e il setup le legge dallo slot
            tags = set(re.findall(TAG_RE.encode(), self.flash.region("FW_MAIN_A", c["image"])))
            if len(tags) != 1:
                raise Fail("%s: non e' una ROM di build.sh update-test" % c["path"])
            c["tag"] = tags.pop().decode()
            if c["tag"] != "ouroBIOS-%s-mrc+update-test-%s" % (update.version_str(c["cap"]["version"]), key):
                raise Fail("%s: la ROM si chiama %s, non ha la versione della capsula %s"
                           % (c["path"], c["tag"], update.version_str(c["cap"]["version"])))
        self.ro = self.flash.region("WP_RO")
        self.esp = Esp(os.path.join(self.tmp, "esp.img"))
        # il TPM 2.0 con i banchi del M920x (libtpms da solo allocherebbe
        # anche SHA-384 e SHA-512)
        self.tpm_state = os.path.join(self.tmp, "tpm20")
        os.makedirs(self.tpm_state)
        r = subprocess.run(["swtpm_setup", "--tpm2", "--tpmstate", self.tpm_state, "--pcr-banks", "sha1,sha256",
                            "--config", "/dev/null"], stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
        if r.returncode != 0:
            raise Fail("swtpm_setup: %s" % r.stdout.strip().splitlines()[-1:])
        self.t0 = time.monotonic()

    def tpm_on(self):
        """swtpm acceso, con lo stato di sempre: le opzioni di QEMU per il TPM."""
        sock = os.path.join(self.tmp, "swtpm.sock")
        if os.path.exists(sock):
            os.remove(sock)
        self.swtpm = subprocess.Popen(["swtpm", "socket", "--tpm2", "--tpmstate", "dir=" + self.tpm_state,
                                       "--ctrl", "type=unixio,path=" + sock,
                                       "--log", "file=%s,level=1" % os.path.join(self.out, "swtpm.log")])
        end = time.monotonic() + 10
        while not os.path.exists(sock):
            if self.swtpm.poll() is not None or time.monotonic() > end:
                raise Fail("swtpm non ha aperto %s (swtpm.log)" % sock)
            time.sleep(0.1)
        return ["-chardev", "socket,id=chrtpm,path=" + sock, "-tpmdev", "emulator,id=tpm0,chardev=chrtpm",
                "-device", "tpm-tis,tpmdev=tpm0"]

    def tpm_off(self):
        if self.swtpm is not None:
            self.swtpm.terminate()
            try:
                self.swtpm.wait(timeout=10)
            except subprocess.TimeoutExpired:
                self.swtpm.kill()
            self.swtpm = None

    # quello che il measured boot non deve mai dire con il TPM acceso
    TPM_ERRORS = ("TPM setup failed", "Failed to extend TPM PCRs", "TPM Error", "TPM LOG: log table is full",
                  "TPM LOG: no SHA-1 digest", "TPM LOG: pre-RAM log is too full", "into TPM log")

    def tpm_check(self, tag, text):
        """Con il TPM: verstage lo ha avviato, se e' arrivato a scegliere
        lo slot, e nessuna misura e' fallita."""
        bad = [e for e in self.TPM_ERRORS if e in text]
        if bad:
            raise Fail("%s: measured boot, nella seriale \"%s\" (serial-%s.log)" % (tag, bad[0], tag))
        # PCR 10 e' del sistema operativo (IMA): il firmware non lo tocca (patch 0202)
        pcr10 = re.search(r"TPM: Digest of `([^`]*)` to PCR 10", text)
        if pcr10:
            raise Fail("%s: il firmware ha esteso PCR 10, quello di IMA, con %s (serial-%s.log)"
                       % (tag, pcr10.group(1), tag))
        if re.search(r"Slot [AB] is selected", text):
            if "TPM: setup succeeded" not in text:
                raise Fail("%s: vboot ha scelto lo slot senza che verstage avviasse il TPM (serial-%s.log)"
                           % (tag, tag))
            self.measured += 1
        # verificato lo slot, vboot misura modo di avvio, HWID e versione
        # (in PCR 1, patch 0202) e la romstage dello slot ricopia il registro
        if "romstage starting" in text:
            for name in ("VBOOT: boot mode", "VBOOT: GBB HWID", "VBOOT: firmware ver"):
                if not re.search(r"TPM: Digest of `%s` to PCR 1 measured" % name, text):
                    raise Fail("%s: verstage non ha misurato \"%s\" in PCR 1 (serial-%s.log)" % (tag, name, tag))
        # il registro che coreboot passa al payload, stampato prima di
        # avviarlo: le misure di vboot del bootblock ci devono essere, non
        # solo nei PCR. Da coreboot 26.12 il registro parte al suo primo uso
        # (ef7652a5) e il CRTM (FMAP e bootblock) si misura al primo file di
        # CBFS, dopo i tre PCR 1 di vboot: le prime cinque voci sono quelle,
        # in quell'ordine. Fino alla v1.8.0-rc1 la patch 0204 misurava il
        # CRTM per primo; la parte RO delle macchine (v1.5.0) lo fa ancora,
        # e un registro per PCR si ripercorre lo stesso
        dump = text.split("coreboot TPM 2.0 measurements:", 1)
        if len(dump) == 2:
            names = re.findall(r"PCR-(\d+) [0-9a-f]+ SHA256 \[([^\]]*)\]", dump[1].split("Jumping to boot code")[0])
            want = [("1", "VBOOT: boot mode"), ("1", "VBOOT: GBB HWID"), ("1", "VBOOT: firmware ver"),
                    ("2", "FMAP: FMAP"), ("2", "CBFS: bootblock")]
            if names[:5] != want:
                raise Fail("%s: il registro di coreboot comincia con %s, atteso %s (serial-%s.log)"
                           % (tag, names[:5], want, tag))

    def close(self, keep_flash=False):
        """QEMU spento, i file temporanei via; con keep_flash il flash in DIR."""
        self.tpm_off()
        if self.m is not None:
            self.m.halt()
            if keep_flash and os.path.exists(self.m.flash):
                shutil.copyfile(self.m.flash, os.path.join(self.out, "flash-fine.rom"))
            self.m.close()
        if self.tmp:
            shutil.rmtree(self.tmp, ignore_errors=True)

    def ok(self, text):
        self.steps.append("%3.0f s  %s" % (time.monotonic() - self.t0, text))
        print("  ok  %s" % self.steps[-1], flush=True)

    # --- gli avvii ------------------------------------------------------------

    def boot(self, tag, trace=None, cut_at=None, tpm=True):
        """boot_once() con il TPM (tpm) acceso per quell'avvio e spento dopo,
        e i controlli del measured boot sulla seriale."""
        try:
            how, text = self.boot_once(tag, trace, cut_at, self.tpm_on() if tpm else [])
        finally:
            self.tpm_off()
        if tpm:
            self.tpm_check(tag, text)
        return how, text

    def boot_once(self, tag, trace, cut_at, tpm_args):
        """Un avvio fino al payload che, pubblicato l'ESRT e fallito l'avvio
        dal disco, aspetta un tasto ("booted"), fino a un reset (QEMU esce:
        "reset") o, con cut_at (una funzione della seriale), finche' e' vera:
        allora si toglie la corrente ("cut"). Torna (come e' finito,
        seriale)."""
        extra = self.esp.qemu_args() + (self.usb.qemu_args() if self.usb else []) + tpm_args
        if trace:
            # i byte scritti uno a uno e quelli del buffer di scrittura (0xE8),
            # le cancellazioni dei blocchi
            extra += ["-trace", "pflash_data_write*", "-trace", "pflash_write_block_erase", "-D", trace]
        self.m.boot(tag, extra)
        end = time.monotonic() + self.timeout
        while True:
            time.sleep(0.1 if cut_at else 0.3)
            text = self.m.serial_text()
            if self.m.proc.poll() is not None:
                self.m.halt()
                return "reset", self.m.serial_text()
            if cut_at and cut_at(text):
                self.m.cut()
                return "cut", self.m.serial_text()
            if self.idle(text):
                self.m.halt()
                return "booted", self.m.serial_text()
            if time.monotonic() > end:
                self.m.halt()
                raise Fail("%s: dopo %d s ne' il payload ne' un reset (serial-%s.log)"
                           % (tag, self.timeout, tag))

    def expect(self, tag, how, text, want):
        if how != want:
            what = {"reset": "un reset", "booted": "il payload fino all'avvio dal disco",
                    "cut": "l'interruzione"}
            raise Fail("%s: atteso %s, invece %s (serial-%s.log)" % (tag, what[want], what[how], tag))

    def running(self, tag, text, slot, key):
        """Nella seriale: vboot ha scelto slot e la romstage e' quella della ROM key."""
        sel = re.findall(r"Slot ([AB]) is selected", text)
        if sel != [slot]:
            raise Fail("%s: vboot ha scelto %s, atteso lo slot %s" % (tag, sel or "nessuno slot", slot))
        tags = re.findall(r"(%s)\S* .*romstage starting" % TAG_RE, text)
        if tags != [self.caps[key]["tag"]]:
            raise Fail("%s: romstage %s, attesa quella di %s" % (tag, tags or "assente", self.caps[key]["tag"]))

    def confirmed(self, tag, text, slot, key, trying, last):
        """Un avvio arrivato al payload, dallo slot giusto. Se vboot lo stava
        provando (trying), il payload lo deve aver confermato; se no vboot lo
        avvia senza prova (risultato "-") e non c'e' niente da confermare.
        Nell'ESRT il firmware di sistema con la versione della ROM key e
        l'ultimo tentativo last (versione della capsula, stato; None: quello
        che c'e')."""
        self.running(tag, text, slot, key)
        m = re.search(r"Capsules: firmware slot marked good: (\S+)", text)
        if not m or m.group(1) != "Success":
            raise Fail("%s: il payload non ha mandato la conferma dello slot (%s)" % (tag, m.group(1) if m else "-"))
        st = self.flash.nv()
        want = NV_SUCCESS if trying else NV_UNKNOWN
        if not st["valid"] or SLOTS[st["tried"]] != slot or st["result"] != want:
            raise Fail("%s: RW_NVRAM %s, atteso lo slot %s %s" % (tag, nv_str(st), slot, update.NV_RESULTS[want]))
        rows = [r for r in ESRT_ROW.findall(text) if uuid.UUID(r[0]).bytes_le == self.guid]
        if len(rows) != 1:
            raise Fail("%s: nell'ESRT %d righe del firmware, attesa una" % (tag, len(rows)))
        kind, ver, lsv, _, aver, astat = rows[0][1], *(int(x, 16) for x in rows[0][2:])
        cap = self.caps[key]["cap"]
        got = (kind, ver, lsv, aver, astat)
        exp = ("System FW", cap["version"], cap["lsv"]) + (tuple(last) if last else (aver, astat))
        if got != exp:
            raise Fail("%s: ESRT %s %s minima %s, ultimo %s stato 0x%x; attesi %s %s minima %s, ultimo %s stato 0x%x"
                       % ((tag, kind, update.version_str(ver), update.version_str(lsv), update.version_str(aver), astat)
                          + (exp[0], update.version_str(exp[1]), update.version_str(exp[2]),
                             update.version_str(exp[3]), exp[4])))

    def stage(self, key, drive=None, path=None):
        """La capsula nell'ESP (o in drive; path al posto di quella di key),
        il bit in OsIndications, RW_MRC_CACHE pieno: la capsula lo deve
        riscrivere, o lasciare com'e' se non lo nomina."""
        (drive or self.esp).put(path or self.caps[key]["path"], "ouroBIOS-%s.cap" % key)
        self.flash.set_var("OsIndications", EFI_GLOBAL, update.VAR_ATTRS,
                           struct.pack("<Q", self.flash.os_indications() | update.FILE_CAPSULE_DELIVERY))
        self.flash.fill("RW_MRC_CACHE", 0x5A)

    def capsule_boot(self, tag, key, running, trace=None, keep_cache=False):
        """Un avvio con la capsula key mentre gira lo slot running: il payload
        scrive solo l'altro slot, chiede a vboot di provarlo e riavvia. Con
        keep_cache la capsula non nomina RW_MRC_CACHE, che resta com'era."""
        before = self.flash.data()
        target = "B" if running == "A" else "A"
        how, text = self.boot(tag, trace=trace)
        self.expect(tag, how, text, "reset")
        if not re.search(r"Slot %s is selected" % running, text):
            raise Fail("%s: la capsula non e' partita dallo slot %s" % (tag, running))
        for want in ("Capsules: ouroBIOS-%s.cap loaded" % key,
                     "vboot runs slot %s, updating slot %s" % (running, target),
                     "Capsules: capsule 1 of 1: Success"):
            if want not in text:
                raise Fail("%s: nella seriale manca \"%s\"" % (tag, want))
        after = self.flash.data()
        image = self.caps[key]["image"]
        if self.flash.region("WP_RO", after) != self.ro:
            raise Fail("%s: la parte RO e' cambiata" % tag)
        if self.flash.region("RW_SECTION_" + running, after) != self.flash.region("RW_SECTION_" + running, before):
            raise Fail("%s: scritto lo slot %s, quello che gira" % (tag, running))
        if self.flash.region("RW_SECTION_" + target, after) != self.flash.region("RW_SECTION_" + target, image):
            raise Fail("%s: lo slot %s non e' quello della capsula %s" % (tag, target, key))
        if keep_cache:
            if self.flash.region("RW_MRC_CACHE", after) != self.flash.region("RW_MRC_CACHE", before):
                raise Fail("%s: RW_MRC_CACHE cambiato, la capsula non lo nomina" % tag)
        elif self.flash.region("RW_MRC_CACHE", after) != self.flash.region("RW_MRC_CACHE", image):
            raise Fail("%s: RW_MRC_CACHE non riscritto dalla capsula" % tag)
        st = self.flash.nv()
        if not st["valid"] or SLOTS[st["try_next"]] != target or st["try_count"] != 2:
            raise Fail("%s: RW_NVRAM %s, atteso: prossimo lo slot %s, 2 tentativi" % (tag, nv_str(st), target))
        for drive, where in ((self.esp, "nell'ESP"), (self.usb, "nella chiavetta USB")):
            if drive and drive.files():
                raise Fail("%s: la capsula e' ancora %s: %s" % (tag, where, drive.files()))
        if self.flash.os_indications() & update.FILE_CAPSULE_DELIVERY:
            raise Fail("%s: il bit delle capsule su disco e' ancora in OsIndications" % tag)
        fmp = self.flash.fmp_state(FMP_DXE_GUID)
        want = self.caps[key]["cap"]["version"]
        if not fmp or fmp["status"] != 0 or fmp["attempt"] != want:
            raise Fail("%s: FmpState %s, atteso l'ultimo tentativo %s riuscito"
                       % (tag, fmp, update.version_str(want)))
        return text

    def refused_boot(self, tag, kind, running, why, attempt):
        """Un avvio con la capsula self.refused[kind] mentre gira lo slot
        running: il payload la carica e la rifiuta prima di scrivere (why
        nella seriale), poi riavvia. Nessun byte scritto negli slot o nella
        parte RO, nemmeno per la traccia del pflash, e RW_MRC_CACHE com'era;
        nessuna richiesta a vboot; la capsula tolta e il bit spento; FmpState
        con l'ultimo tentativo (attempt, INVALID_IMAGE). Se vboot stava
        provando lo slot (tentativi rimasti), il payload lo ha confermato
        prima degli aggiornamenti (patch edk2/0046): l'avvio non consuma un
        tentativo di uno slot che funziona."""
        f = self.flash
        name = "B-" + kind
        self.stage(name, path=self.refused[kind]["path"])
        before = f.data()
        tries = f.nv()["try_count"]
        trace = os.path.join(self.tmp, "pflash.trace")
        how, text = self.boot(tag, trace=trace)
        self.expect(tag, how, text, "reset")
        if not re.search(r"Slot %s is selected" % running, text):
            raise Fail("%s: la capsula non e' partita dallo slot %s" % (tag, running))
        for want in ("Capsules: firmware slot marked good before the updates: Success",
                     "Capsules: ouroBIOS-%s.cap loaded" % name, why):
            if want not in text:
                raise Fail("%s: nella seriale manca \"%s\" (serial-%s.log)" % (tag, want, tag))
        m = re.search(r"Capsules: capsule 1 of 1: (\S+)", text)
        if not m or m.group(1) == "Success":
            raise Fail("%s: la capsula non e' stata rifiutata (%s)" % (tag, m.group(1) if m else "nessun esito"))
        if "updating slot" in text:
            raise Fail("%s: il payload ha cominciato a scrivere uno slot" % tag)
        # RW_MRC_CACHE lo dice il contenuto (pieno di 0x5A: la capsula lo
        # riscriverebbe con quello dell'immagine), non la traccia: per sapere
        # se il flash e' scrivibile, boot_device_init() di coreboot per QEMU
        # (qemu-i440fx/rom_media.c), in ramstage e in SMM, riscrive con il
        # suo valore il primo byte del flash che non e' 0xFF e non finisce
        # con 0, ed e' il primo di RW_MRC_CACHE
        areas = ("WP_RO", "RW_SECTION_A", "RW_SECTION_B")
        hits, total = traced_writes(trace, f.areas, areas)
        os.remove(trace)
        if total == 0:
            raise Fail("%s: la traccia del pflash di QEMU e' vuota (-trace non supportato?)" % tag)
        if any(hits.values()):
            raise Fail("%s: scritti %s" % (tag, ", ".join("%d byte in %s" % (n, a) for a, n in hits.items() if n)))
        after = f.data()
        for area in areas + ("RW_MRC_CACHE",):
            if f.region(area, after) != f.region(area, before):
                raise Fail("%s: %s cambiato" % (tag, area))
        st = f.nv()
        want = NV_SUCCESS if tries > 0 else NV_UNKNOWN
        if not st["valid"] or SLOTS[st["tried"]] != running or SLOTS[st["try_next"]] != running \
                or st["result"] != want or st["try_count"] != max(tries - 1, 0):
            raise Fail("%s: RW_NVRAM %s, atteso lo slot %s %s, %d tentativi, nessuno chiesto per l'altro"
                       % (tag, nv_str(st), running, update.NV_RESULTS[want], max(tries - 1, 0)))
        if self.esp.files():
            raise Fail("%s: la capsula e' ancora nell'ESP: %s" % (tag, self.esp.files()))
        if f.os_indications() & update.FILE_CAPSULE_DELIVERY:
            raise Fail("%s: il bit delle capsule su disco e' ancora in OsIndications" % tag)
        if f.var(MARK_NAME, MARK_GUID) != MARK_DATA:
            raise Fail("%s: la variabile %s non c'e' piu' (SMMSTORE scritto?)" % (tag, MARK_NAME))
        fmp = f.fmp_state(FMP_DXE_GUID)
        if not fmp or fmp["status"] != INVALID_IMAGE or fmp["attempt"] != attempt:
            raise Fail("%s: FmpState %s, atteso l'ultimo tentativo %s, stato 0x%x"
                       % (tag, fmp, update.version_str(attempt) if attempt else "0", INVALID_IMAGE))
        return total, tries

    def fill_nv(self):
        """RW_NVRAM pieno: il record corrente ripetuto fino in fondo, come
        dopo molti avvii. Torna quanti record ci sono."""
        off, size = self.flash.areas["RW_NVRAM"]
        region = self.flash.region("RW_NVRAM")
        st = update.nv_state(region)
        if not st["valid"]:
            raise Fail("RW_NVRAM senza un record valido da ripetere")
        rec = region[st["offset"]:st["offset"] + update.NV_RECORD]
        used = st["used"] * update.NV_RECORD
        self.flash.write(off + used, rec * ((size - used) // update.NV_RECORD))
        return self.flash.nv()["used"]

    # --- il setup -------------------------------------------------------------

    # LvglPkg, quando una pagina e' disegnata e aspetta i tasti; la pagina
    # Firmware Update, quando si apre (patch edk2/0020)
    LVGL_PAGE = "LvglRenderer: entering event loop"
    FW_PAGE = re.compile(r"FirmwareUpdate: slot ([AB]) runs (.*?), slot ([AB]) holds (.*?)\r?\n")
    FW_MESSAGE = re.compile(r"FirmwareUpdate: (.*?)\r?\n")

    def keys_then(self, tag, keys, what, test):
        """Lascia finire il disegno della pagina, preme keys e aspetta che la
        seriale soddisfi test."""
        time.sleep(2)
        self.m.key(*keys)
        return self.m.wait("%s: %s (serial-%s.log)" % (tag, what, tag),
                           lambda: (self.m.alive(), test(self.m.serial_text()))[1], self.timeout)

    def setup_other_slot(self, tag, running, other, other_key):
        """Un avvio della ROM con lo schermo: Esc apre il setup, Giu' e Invio
        System Configuration, Giu' e Invio la pagina Firmware Update, che deve
        mostrare gli slot; Su porta all'ultima voce, "Go back to" la release
        dell'altro slot, Invio chiede la conferma, Y conferma. coreboot fa
        provare l'altro slot a vboot e il sistema riparte (QEMU esce). Nel
        flash: nessuno slot scritto, RW_MRC_CACHE cancellato, l'altro slot
        prossimo con due tentativi."""
        m = self.m
        want = self.caps[other_key]["tag"]
        self.flash.fill("RW_MRC_CACHE", 0x5A)
        before = self.flash.data()
        try:
            self.setup_keys(tag, running, other, other_key, want)
        finally:
            m.halt()
            self.tpm_off()
        text = m.serial_text()
        self.tpm_check(tag, text)
        for line in ("VBNV: slot %s next, 2 tries" % other,
                     "FirmwareUpdate: slot %s next, %s, restarting" % (other, want)):
            if line not in text:
                raise Fail("%s: nella seriale manca \"%s\"" % (tag, line))

        after = self.flash.data()
        for area in ("WP_RO", "RW_SECTION_A", "RW_SECTION_B"):
            if self.flash.region(area, after) != self.flash.region(area, before):
                raise Fail("%s: scritto %s" % (tag, area))
        if self.flash.region("RW_MRC_CACHE", after).strip(b"\xff"):
            raise Fail("%s: RW_MRC_CACHE non cancellato" % tag)
        st = self.flash.nv()
        if (not st["valid"] or SLOTS[st["try_next"]] != other or st["try_count"] != 2
                or SLOTS[st["tried"]] != running or st["result"] != NV_SUCCESS):
            raise Fail("%s: RW_NVRAM %s, atteso: prossimo lo slot %s, 2 tentativi, %s confermato"
                       % (tag, nv_str(st), other, running))
        return text

    def setup_keys(self, tag, running, other, other_key, want):
        """L'avvio di setup_other_slot(), con il TPM, fino al riavvio dopo Y."""
        m = self.m
        m.boot(tag, self.esp.qemu_args() + self.tpm_on())
        m.wait("%s: coreboot non e' arrivato al payload (serial-%s.log)" % (tag, tag),
               lambda: (m.alive(), "Jumping to boot code" in m.serial_text())[1], self.timeout)

        def opened():
            text = m.serial_text()
            if self.idle(text):
                raise Fail("%s: Esc non ha aperto il setup, il payload ha provato il disco" % tag)
            if self.LVGL_PAGE in text:
                return True
            m.key("esc")
            return False
        m.wait("%s: Esc non ha aperto il setup (serial-%s.log)" % (tag, tag), opened, self.timeout)
        pages = m.serial_text().count(self.LVGL_PAGE)
        self.keys_then(tag, ("down", "ret"), "Giu' e Invio non hanno aperto un'altra pagina",
                       lambda t: t.count(self.LVGL_PAGE) > pages)

        def fw_page(t):
            # la pagina si apre (FW_PAGE), poi LvglPkg la disegna
            found = self.FW_PAGE.search(t)
            return found if found and self.LVGL_PAGE in t[found.end():] else None
        page = self.keys_then(tag, ("down", "ret"), "la pagina Firmware Update non si e' aperta", fw_page)
        got = page.groups()
        exp = (running, self.caps[self.key_of(running)]["tag"], other, want)
        if got != exp:
            raise Fail("%s: la pagina Firmware Update dice slot %s con %s, l'altro %s con %s; attesi %s, %s, %s, %s"
                       % ((tag,) + got + exp))
        time.sleep(2)
        m.shot("%s-firmware-update" % tag)

        # Su porta dalla prima voce all'ultima, "Go back to": se la pagina
        # avesse altre voci dopo, Invio aprirebbe quella e il messaggio dopo
        # non sarebbe la domanda attesa
        said = len(self.FW_MESSAGE.findall(m.serial_text()))
        msg = self.keys_then(tag, ("up", "ret"), "nessun messaggio dopo Su e Invio sulla pagina Firmware Update",
                             lambda t: len(self.FW_MESSAGE.findall(t)) > said and self.FW_MESSAGE.findall(t)[said])
        if not msg.startswith("Start %s, in slot %s, from now on?" % (want, other)):
            raise Fail("%s: dopo Su e Invio la pagina Firmware Update dice \"%s\", non chiede di avviare %s"
                       % (tag, msg, want))
        time.sleep(2)
        m.shot("%s-conferma" % tag)
        m.key("y")
        m.wait("%s: confermato con Y, il sistema non e' ripartito (serial-%s.log)" % (tag, tag),
               lambda: m.proc.poll() is not None, self.timeout)

    def key_of(self, slot):
        """La ROM (A, B, C, D) che lo slot ha nel flash, dal nome nel suo CBFS."""
        tags = set(re.findall(TAG_RE.encode(), self.flash.region("FW_MAIN_" + slot)))
        for k, c in self.caps.items():
            if tags == {c["tag"].encode()}:
                return k
        raise Fail("lo slot %s non ha una sola ROM della prova: %s" % (slot, tags or "nessuna"))

    def os_boot(self, tag, running):
        """Un avvio fino al "sistema operativo" (slot-lock-test.efi), una voce
        di boot: chiede l'altro slot a coreboot prima di ExitBootServices(),
        come un boot loader, e dopo, come un sistema operativo. coreboot deve
        rifiutarlo le due volte (SMMSTORE_RET_FAILURE, 1); RW_NVRAM non deve
        cambiare slot. Nella mappa della memoria di ExitBootServices() nessuna
        area riservata con EFI_MEMORY_RUNTIME, tutta libera la memoria da 1 MiB
        a 1 GiB (edk2/0030) e il com buffer di SMMSTORE, con la pagina degli
        argomenti dopo il blocco, MMIO con EFI_MEMORY_RUNTIME (0134,
        edk2/0029); la finestra ECAM della tabella MCFG memoria riservata in
        tutta la sua estensione (edk2/0052), come la vuole "fwts mcfg"."""
        m = self.m
        mark = re.compile(r"ouroBIOS slot lock test: (TRY_OTHER (before|after) ExitBootServices: (\d+)|.*failed)\r?\n")
        def done():
            m.alive()
            return any(when == "after" or line.endswith("failed") for line, when, _ in mark.findall(m.serial_text()))
        self.esp.put_os(self.lock_test)
        try:
            m.boot(tag, self.esp.qemu_args() + self.tpm_on())
            m.wait("%s: il payload non ha avviato slot-lock-test.efi, o non ha risposto (serial-%s.log)"
                   % (tag, tag), done, self.timeout)
            m.halt()
        finally:
            self.tpm_off()
            self.esp.del_os()
        text = m.serial_text()
        self.tpm_check(tag, text)
        got = {when: int(ret) for _, when, ret in mark.findall(text) if when}
        if set(got) != {"before", "after"}:
            raise Fail("%s: %s" % (tag, "; ".join(x[0] for x in mark.findall(text)) or "nessuna risposta"))
        if "Capsules: switch to the other firmware slot locked: Success" not in text:
            raise Fail("%s: il payload non ha bloccato l'altro slot prima di avviare la voce di boot" % tag)
        for when in ("before", "after"):
            if got[when] != 1:
                raise Fail("%s: %s ExitBootServices() coreboot ha risposto %d, non 1 (SMMSTORE_RET_FAILURE)"
                           % (tag, {"before": "prima di", "after": "dopo"}[when], got[when]))
        if text.count("SMMSTORE: the other vboot slot is locked until reboot") != 2:
            raise Fail("%s: coreboot non dice due volte che l'altro slot e' bloccato" % tag)
        mm = re.search(r"ouroBIOS slot lock test: memory map: reserved runtime (\d+), "
                       r"free from 1 MiB to 1 GiB: (\d+) MiB([^\r\n]*)\r?\n", text)
        if not mm:
            raise Fail("%s: slot-lock-test.efi non ha scritto la mappa della memoria" % tag)
        if int(mm.group(1)) != 0:
            raise Fail("%s: %s aree riservate con EFI_MEMORY_RUNTIME nella mappa della memoria"
                       % (tag, mm.group(1)))
        if int(mm.group(2)) != 1023:
            raise Fail("%s: libera da 1 MiB a 1 GiB solo %s MiB su 1023%s (edk2/0030)"
                       % (tag, mm.group(2), mm.group(3)))
        cb = re.search(r"ouroBIOS slot lock test: SMMSTORE com buffer: (\d+) KiB, block (\d+) KiB, "
                       r"runtime MMIO (\d+) KiB([^\r\n]*)\r?\n", text)
        if not cb:
            raise Fail("%s: slot-lock-test.efi non ha trovato il com buffer di SMMSTORE nell'HOB" % tag)
        size, block, mmio = int(cb.group(1)), int(cb.group(2)), int(cb.group(3))
        if size < block + 4:
            raise Fail("%s: com buffer di SMMSTORE di %d KiB, senza la pagina degli argomenti dopo il "
                       "blocco di %d KiB (0134)" % (tag, size, block))
        if mmio != size:
            raise Fail("%s: del com buffer di SMMSTORE solo %d KiB su %d MMIO con EFI_MEMORY_RUNTIME%s "
                       "(edk2/0029)" % (tag, mmio, size, cb.group(4)))
        ec = re.search(r"ouroBIOS slot lock test: MCFG ECAM: (no MCFG|base (\d+) MiB, (\d+) MiB, "
                       r"reserved (\d+) MiB([^\r\n]*))\r?\n", text)
        if not ec:
            raise Fail("%s: slot-lock-test.efi non ha scritto la finestra ECAM" % tag)
        if ec.group(1) == "no MCFG":
            raise Fail("%s: nessuna tabella MCFG tra le tabelle ACPI della tabella di sistema" % tag)
        if int(ec.group(4)) != int(ec.group(3)):
            raise Fail("%s: della finestra ECAM di MCFG (a %s MiB) solo %s MiB su %s memoria riservata "
                       "nella mappa della memoria%s (edk2/0052)"
                       % (tag, ec.group(2), ec.group(4), ec.group(3), ec.group(5)))
        st = self.flash.nv()
        if not st["valid"] or SLOTS[st["try_next"]] != running or SLOTS[st["tried"]] != running:
            raise Fail("%s: RW_NVRAM %s, atteso lo slot %s, quello che gira" % (tag, nv_str(st), running))

    def driver_boots(self, tag, running):
        """Codice che non e' del firmware prima di ogni voce di boot: la voce
        Driver0000, slot-lock-driver.efi dell'ESP, che appena parte chiede a
        coreboot l'altro slot. Il payload deve aver armato i blocchi prima di
        caricarlo (ThirdPartyImageLockLib, edk2/0068): coreboot rifiuta
        (SMMSTORE_RET_FAILURE, 1) e RW_NVRAM non cambia slot. Poi lo stesso
        con la richiesta del setup in OsIndications (BOOT_TO_FW_UI), come la
        scrive un sistema operativo: il payload non carica il driver, spegne
        la richiesta e avvia il menu, con i blocchi aperti per il setup."""
        m, f = self.m, self.flash
        armed = "ThirdPartyImageLockLib: switch to the other firmware slot locked: Success"
        refused = "ThirdPartyImageLockLib: image refused: this boot goes to the setup"
        f.set_var("Driver0000", EFI_GLOBAL, update.VAR_ATTRS, driver_option())
        f.set_var("DriverOrder", EFI_GLOBAL, update.VAR_ATTRS, struct.pack("<H", 0))
        self.esp.put_driver(self.lock_driver)
        try:
            # 1. un avvio qualsiasi: il driver parte, con i blocchi armati
            how, text = self.boot(tag + "-driver")
            self.expect(tag + "-driver", how, text, "booted")
            got = re.findall(re.escape(DRIVER_LINE) + r"(\d)", text)
            if len(got) != 1:
                raise Fail("%s: il driver della voce Driver0000 e' partito %d volte, non una (serial-%s-driver.log)"
                           % (tag, len(got), tag))
            if armed not in text or text.index(armed) > text.index(DRIVER_LINE):
                raise Fail("%s: il payload non ha bloccato l'altro slot prima di caricare il driver" % tag)
            if got[0] != "1":
                raise Fail("%s: al driver della voce Driver0000 coreboot ha risposto %s, non 1 "
                           "(SMMSTORE_RET_FAILURE)" % (tag, got[0]))
            if "SMMSTORE: the other vboot slot is locked until reboot" not in text:
                raise Fail("%s: coreboot non dice che l'altro slot e' bloccato" % tag)
            st = f.nv()
            if not st["valid"] or SLOTS[st["try_next"]] != running or SLOTS[st["tried"]] != running:
                raise Fail("%s: RW_NVRAM %s dopo il driver, atteso lo slot %s, quello che gira"
                           % (tag, nv_str(st), running))

            # 2. l'avvio chiesto verso il setup: il driver non parte
            f.set_var("OsIndications", EFI_GLOBAL, update.VAR_ATTRS,
                      struct.pack("<Q", f.os_indications() | EFI_OS_INDICATIONS_BOOT_TO_FW_UI))

            def menu():
                m.alive()
                t = m.serial_text()
                return refused in t and "[Bds] Booting Boot Manager Menu." in t[t.index(refused):]
            try:
                m.boot(tag + "-setup", self.esp.qemu_args() + self.tpm_on())
                m.wait("%s: il payload non ha rifiutato il driver e avviato il menu (serial-%s-setup.log)"
                       % (tag, tag), menu, self.timeout)
                m.halt()
            finally:
                self.tpm_off()
            text = m.serial_text()
            self.tpm_check(tag + "-setup", text)
            if DRIVER_LINE in text:
                raise Fail("%s: il driver e' partito anche nell'avvio chiesto verso il setup" % tag)
            if armed in text:
                raise Fail("%s: nell'avvio chiesto verso il setup i blocchi sono stati armati prima del menu" % tag)
            if f.os_indications() & EFI_OS_INDICATIONS_BOOT_TO_FW_UI:
                raise Fail("%s: la richiesta del setup e' ancora in OsIndications" % tag)
        finally:
            f.del_var("Driver0000", EFI_GLOBAL)
            f.del_var("DriverOrder", EFI_GLOBAL)
            self.esp.del_driver()

    # --- la prova -------------------------------------------------------------

    def run(self):
        self.setup()
        f = self.flash
        v = {k: c["cap"]["version"] for k, c in self.caps.items()}
        # 1. la ROM A
        how, text = self.boot("1-A")
        self.expect("1-A", how, text, "booted")
        self.confirmed("1-A", text, "A", "A", trying=False, last=(0, 0))
        f.set_var(MARK_NAME, MARK_GUID, update.VAR_ATTRS, MARK_DATA)
        self.ok("ROM A: vboot avvia lo slot A; nell'ESRT il firmware di sistema %s, nessun aggiornamento"
                % update.version_str(v["A"]))

        # 2-3. capsula B: lo slot B, poi B confermato
        self.stage("B")
        self.capsule_boot("2-capsula-B", "B", "A")
        self.ok("capsula B: scritto lo slot B (non quello che gira) e RW_MRC_CACHE, RO e slot A "
                "uguali, capsula tolta dall'ESP, OsIndications spento, 2 tentativi per B")
        how, text = self.boot("3-B")
        self.expect("3-B", how, text, "booted")
        self.confirmed("3-B", text, "B", "B", trying=True, last=(v["B"], 0))
        self.ok("vboot prova lo slot B, il payload lo conferma; ESRT %s, ultimo tentativo riuscito"
                % update.version_str(v["B"]))

        # 4. capsula C: ora si scrive lo slot A
        self.stage("C")
        self.capsule_boot("4-capsula-C", "C", "B")
        how, text = self.boot("4-C")
        self.expect("4-C", how, text, "booted")
        self.confirmed("4-C", text, "A", "C", trying=True, last=(v["C"], 0))
        self.ok("capsula C: scritto lo slot A, che ora non girava; vboot avvia C dallo slot A")

        # 5. capsula B: la release dell'altro slot, nessun blocco da scrivere
        self.stage("B")
        trace = os.path.join(self.tmp, "pflash.trace")
        self.capsule_boot("5-ritorno-B", "B", "A", trace=trace)
        hits, total = traced_writes(trace, f.areas, ("WP_RO", "RW_SECTION_A", "RW_SECTION_B"))
        if total == 0:
            raise Fail("5-ritorno-B: la traccia del pflash di QEMU e' vuota (-trace non supportato?)")
        if any(hits.values()):
            raise Fail("5-ritorno-B: scritti %s" % ", ".join("%d byte in %s" % (n, a) for a, n in hits.items() if n))
        os.remove(trace)
        how, text = self.boot("5-B")
        self.expect("5-B", how, text, "booted")
        self.confirmed("5-B", text, "B", "B", trying=True, last=(v["B"], 0))
        self.ok("capsula B con B gia' nell'altro slot (rollback): %d scritture del pflash, nessuna "
                "negli slot o nella parte RO; vboot torna a B" % total)

        # 6. capsula A, poi lo slot A rovinato: vboot lo scarta e resta su B
        self.stage("A")
        self.capsule_boot("6-capsula-A", "A", "B")
        # un byte nel primo file del CBFS (la romstage, da 0x80): dentro
        # il corpo che vboot verifica qualunque sia la dimensione dello slot
        off = f.areas["FW_MAIN_A"][0] + 0x100
        f.write(off, bytes([f.data()[off] ^ 0xFF]))
        how, text = self.boot("6-A-rovinato")
        self.expect("6-A-rovinato", how, text, "reset")
        if "vboot: reboot requested" not in text or "Slot A is selected" in text:
            raise Fail("6-A-rovinato: vboot non ha scartato lo slot A rovinato")
        how, text = self.boot("6-B")
        self.expect("6-B", how, text, "booted")
        # la capsula A e' stata scritta, l'ESRT lo dice; gira ancora B
        self.confirmed("6-B", text, "B", "B", trying=False, last=(v["A"], 0))
        st = f.nv()
        if SLOTS[st["prev_tried"]] != "A" or st["prev_result"] != NV_FAILURE:
            raise Fail("6-B: RW_NVRAM %s, atteso lo slot A fallito" % nv_str(st))
        self.ok("slot A scritto e poi rovinato nel flash: vboot non lo verifica, riavvia, torna a B "
                "e segna A fallito")

        # 7. capsula A di nuovo, poi due avvii interrotti: vboot torna a B
        self.stage("A")
        self.capsule_boot("7-capsula-A", "A", "B")
        for i, left in ((1, 1), (2, 0)):
            tag = "7-interrotto-%d" % i
            how, text = self.boot(tag, cut_at=lambda t: "Slot A is selected" in t)
            self.expect(tag, how, text, "cut")
            st = f.nv()
            if SLOTS[st["tried"]] != "A" or st["result"] != NV_TRYING or st["try_count"] != left:
                raise Fail("%s: RW_NVRAM %s, atteso lo slot A in prova, %d tentativi" % (tag, nv_str(st), left))
        how, text = self.boot("7-B")
        self.expect("7-B", how, text, "booted")
        self.confirmed("7-B", text, "B", "B", trying=False, last=(v["A"], 0))
        if "try_count used up; falling back to slot B" not in text:
            raise Fail("7-B: vboot non dice di aver finito i tentativi dello slot A")
        st = f.nv()
        if SLOTS[st["prev_tried"]] != "A" or st["prev_result"] != NV_TRYING:
            raise Fail("7-B: RW_NVRAM %s, atteso lo slot A rimasto in prova" % nv_str(st))
        self.ok("capsula A, due avvii interrotti dopo verstage: finiti i tentativi, vboot torna a B")

        # 8. capsula D (con lo schermo) nello slot A, poi dal setup di D di
        # nuovo B, con la conferma; vboot prova B e il payload lo conferma
        self.stage("D")
        self.capsule_boot("8-capsula-D", "D", "B")
        self.setup_other_slot("8-setup-D", "A", "B", "B")
        self.ok("capsula D nello slot A; dal setup di D, Firmware Update: slot A con D, slot B con B, "
                "\"Go back to\" B confermato: vboot provera' B (2 tentativi), RW_MRC_CACHE cancellato, "
                "nessuno slot scritto")
        how, text = self.boot("8-B")
        self.expect("8-B", how, text, "booted")
        self.confirmed("8-B", text, "B", "B", trying=True, last=(v["D"], 0))
        self.ok("vboot prova lo slot B, il payload lo conferma; nell'ESRT %s, ultimo tentativo %s riuscito"
                % (update.version_str(v["B"]), update.version_str(v["D"])))

        # 9. una voce di boot (boot loader, poi sistema operativo) non cambia slot
        self.os_boot("9-sistema", "B")
        self.ok("una voce di boot, prima e dopo ExitBootServices(): il payload ha bloccato il cambio "
                "di slot, coreboot lo rifiuta, RW_NVRAM resta su B; nella mappa della memoria nessuna "
                "area riservata runtime, libera da 1 MiB a 1 GiB, il com buffer di SMMSTORE MMIO runtime, "
                "la finestra ECAM di MCFG riservata")
        if self.lock_driver:
            self.driver_boots("9", "B")
            self.ok("una voce Driver0000, codice non del firmware prima di ogni voce di boot: il payload "
                    "arma i blocchi prima di caricarlo, coreboot rifiuta il cambio di slot; in un avvio "
                    "chiesto verso il setup (OsIndications) non lo carica, e apre il menu con i blocchi aperti")

        # 10. RW_NVRAM pieno: chi scrive dopo (verstage o il payload con la
        # richiesta) lo cancella e riparte dall'inizio
        self.stage("C")
        full = self.fill_nv()
        if full != f.nv()["total"]:
            raise Fail("RW_NVRAM non riempito: %d record su %d" % (full, f.nv()["total"]))
        self.capsule_boot("10-capsula-C-nvram-pieno", "C", "B")
        used = f.nv()["used"]
        if used > 4:
            raise Fail("10-capsula-C-nvram-pieno: RW_NVRAM non ripartito dall'inizio, %d record" % used)
        # due avvii: vboot usa i due tentativi di A, che il payload conferma
        for tag in ("10-C", "10-C-2"):
            how, text = self.boot(tag)
            self.expect(tag, how, text, "booted")
            self.confirmed(tag, text, "A", "C", trying=True, last=(v["C"], 0))
        self.ok("RW_NVRAM pieno (%d record): cancellato e riscritto dall'inizio, la richiesta e' il record "
                "%d; vboot prova C nello slot A per due avvii, il payload lo conferma" % (full, used))

        # 11. corrente tolta a meta' della scrittura dello slot: la capsula
        # e' gia' tolta dall'ESP e il bit da OsIndications, la richiesta non
        # c'e', vboot resta sullo slot di prima (A, finiti i suoi tentativi:
        # se lo stesse ancora provando, al riavvio passerebbe all'altro, a
        # meta', e ne tornerebbe con un reset in piu'). Preparata di nuovo,
        # la capsula finisce lo slot. Gli slot delle ROM differiscono in pochi
        # blocchi (il payload e' lo stesso), che una macchina veloce scrive in
        # meno del giro di controllo: lo slot B prima riempito di 0x5A, cosi'
        # la capsula C ne riscrive ogni blocco. B e' tra il 50% e il 92%
        # dell'immagine: la corrente si toglie dal 70%, a meta' di B
        f.fill("RW_SECTION_B", 0x5A)
        self.stage("C")
        before = f.data()
        how, text = self.boot("11-capsula-C-interrotta", cut_at=lambda t: progress(t) >= 70)
        self.expect("11-capsula-C-interrotta", how, text, "cut")
        cut = progress(text)
        after = f.data()
        image = self.caps["C"]["image"]
        if f.region("WP_RO", after) != self.ro or f.region("RW_SECTION_A", after) != f.region("RW_SECTION_A", before):
            raise Fail("11-capsula-C-interrotta: scritta la parte RO o lo slot A, quello che gira")
        if f.region("RW_SECTION_B", after) in (f.region("RW_SECTION_B", before), f.region("RW_SECTION_B", image)):
            raise Fail("11-capsula-C-interrotta: lo slot B non e' rimasto a meta' (interruzione troppo presto o "
                       "troppo tardi)")
        st = f.nv()
        if not st["valid"] or (SLOTS[st["try_next"]] == "B" and st["try_count"] > 0):
            raise Fail("11-capsula-C-interrotta: RW_NVRAM %s, chiede B prima della fine della scrittura" % nv_str(st))
        how, text = self.boot("11-A")
        self.expect("11-A", how, text, "booted")
        self.confirmed("11-A", text, "A", "C", trying=False, last=None)
        self.stage("C")
        self.capsule_boot("11-capsula-C", "C", "A")
        how, text = self.boot("11-B")
        self.expect("11-B", how, text, "booted")
        self.confirmed("11-B", text, "B", "C", trying=True, last=(v["C"], 0))
        self.ok("corrente tolta a meta' dello slot B (al %d%%): vboot resta su A (slot B a meta', nessuna "
                "richiesta); la stessa capsula, preparata di nuovo, finisce B, che vboot prova e il payload "
                "conferma" % cut)

        # 12. la capsula su una chiavetta USB, come la prepara chi aggiorna
        # dal setup (Firmware Update, Update from a USB drive)
        self.usb = Esp(os.path.join(self.tmp, "usb.img"), usb=True)
        self.stage("A", drive=self.usb)
        self.capsule_boot("12-capsula-A-usb", "A", "B")
        how, text = self.boot("12-A")
        self.expect("12-A", how, text, "booted")
        self.confirmed("12-A", text, "A", "A", trying=True, last=(v["A"], 0))
        self.usb = None
        self.ok("capsula A da una chiavetta USB: scritto lo slot A, capsula tolta dalla chiavetta; vboot "
                "prova A e il payload lo conferma")

        # 13. la capsula di B con SMMSTORE nel manifest: il payload la
        # rifiuta prima di scrivere (patch edk2/0045), dal controllo
        # dell'immagine, che non ha ancora la versione
        if "store" in self.refused:
            total, tries = self.refused_boot("13-capsula-B-smmstore", "store", "A",
                                             "manifest region 'SMMSTORE' is not one an update may write", 0)
            self.ok("capsula di B con SMMSTORE nel manifest: rifiutata prima di scrivere (%d scritture del "
                    "pflash, nessuna negli slot o nella parte RO, RW_MRC_CACHE com'era), nessuna richiesta a "
                    "vboot, la variabile di prova c'e' ancora; ultimo tentativo 0x%x%s"
                    % (total, INVALID_IMAGE, "; lo slot A, in prova, confermato prima" if tries else ""))

        # 14. la capsula di B con il solo slot che gira: rifiutata da
        # SetImage, con la versione di B; l'ESRT dell'avvio dopo lo dice
        if "slot" in self.refused:
            total, _ = self.refused_boot("14-capsula-B-slot-A", "slot", "A",
                                         "the flash has both vboot slots, a manifest without both is refused",
                                         v["B"])
            how, text = self.boot("14-A")
            self.expect("14-A", how, text, "booted")
            self.confirmed("14-A", text, "A", "A", trying=False, last=(v["B"], INVALID_IMAGE))
            self.ok("capsula di B con il solo RW_SECTION_A, lo slot che gira: rifiutata prima di scrivere "
                    "(%d scritture del pflash, nessuna negli slot); l'ESRT dice %s, immagine non valida, e "
                    "gira ancora A" % (total, update.version_str(v["B"])))

        # 15. la capsula di B senza RW_MRC_CACHE nel manifest, come quelle
        # del M920x: lo slot B (ora C) riscritto, il training della RAM no
        if self.keep:
            self.stage("B", path=self.keep["path"])
            self.capsule_boot("15-capsula-B-cache", "B", "A", keep_cache=True)
            how, text = self.boot("15-B")
            self.expect("15-B", how, text, "booted")
            self.confirmed("15-B", text, "B", "B", trying=True, last=(v["B"], 0))
            self.ok("capsula B con i soli slot nel manifest (%s): scritto lo slot B, RW_MRC_CACHE com'era; "
                    "vboot prova B e il payload lo conferma" % " ".join(KEEP_CACHE_REGIONS))

        # 16. senza TPM: verstage non lo avvia, l'avvio continua (patch 0199)
        slot, key = ("B", "B") if self.keep else ("A", "A")
        how, text = self.boot("16-senza-TPM", tpm=False)
        self.expect("16-senza-TPM", how, text, "booted")
        self.running("16-senza-TPM", text, slot, key)
        if "booting without measurements" not in text:
            raise Fail("16-senza-TPM: verstage non dice di continuare senza misure (serial-16-senza-TPM.log)")
        self.ok("measured boot: in %d avvii verstage ha avviato il TPM 2.0 (SHA-1 e SHA-256) e nessuna misura "
                "e' fallita; senza TPM l'avvio arriva al payload dallo slot %s, senza misure" % (self.measured, slot))

        # alla fine
        if f.region("WP_RO") != self.ro:
            raise Fail("la parte RO e' cambiata")
        if f.var(MARK_NAME, MARK_GUID) != MARK_DATA:
            raise Fail("la variabile %s scritta all'inizio non c'e' piu'" % MARK_NAME)
        self.ok("dopo %d capsule, una interrotta, %d rifiutate e un ritorno dal setup: la parte RO e' quella "
                "della ROM A, la variabile UEFI scritta prima degli aggiornamenti c'e' ancora"
                % (11 if self.keep else 10, len(self.refused)))
        return self.steps


def nv_str(st):
    if not st.get("valid"):
        return "nessun record valido"
    return "prossimo %s (%d tentativi), corrente %s %s, precedente %s %s" % (
        SLOTS[st["try_next"]], st["try_count"], SLOTS[st["tried"]], update.NV_RESULTS[st["result"]],
        SLOTS[st["prev_tried"]], update.NV_RESULTS[st["prev_result"]])


def main():
    ap = argparse.ArgumentParser(description="Prova dell'aggiornamento con le capsule (vboot A/B) in QEMU q35")
    ap.add_argument("caps", nargs=len(ROMS), metavar="CAP",
                    help="le capsule %s (tools/build.sh update-test)" % ", ".join(ROMS))
    ap.add_argument("--lock-test", required=True, metavar="EFI",
                    help="tools/efi/slot-lock-test.c compilato (tools/build.sh update-test)")
    ap.add_argument("--lock-driver", metavar="EFI",
                    help="tools/efi/slot-lock-driver.c compilato (tools/build.sh update-test): la voce "
                    "Driver0000 del passo 9")
    ap.add_argument("--keep-cache", metavar="CAP",
                    help="la capsula di B con i soli due slot nel manifest (tools/build.sh update-test, "
                    "B-cache.cap): il passo 15")
    ap.add_argument("--refused-store", metavar="CAP",
                    help="la capsula di B con SMMSTORE nel manifest oltre ai due slot (tools/build.sh "
                    "update-test, B-smmstore.cap): il passo 13, rifiutata")
    ap.add_argument("--refused-slot", metavar="CAP",
                    help="la capsula di B con il solo RW_SECTION_A nel manifest (tools/build.sh update-test, "
                    "B-slot.cap): il passo 14, rifiutata")
    ap.add_argument("--out", default="update-test", help="seriale e riassunto (default: update-test/)")
    ap.add_argument("--timeout", type=float, default=300, help="secondi per ogni avvio (default 300)")
    args = ap.parse_args()
    for tool in ("qemu-system-x86_64", "mformat", "mcopy", "mdir", "mmd", "mdel", "swtpm", "swtpm_setup"):
        if not shutil.which(tool):
            sys.exit("serve %s (Debian/Ubuntu: apt install qemu-system-x86 mtools swtpm swtpm-tools)" % tool)
    os.makedirs(args.out, exist_ok=True)
    test = UpdateTest(args.caps, args.lock_test, args.out, args.timeout, args.keep_cache,
                      args.refused_store, args.refused_slot, args.lock_driver)
    passed = False
    try:
        test.run()
        passed = True
    except (Fail, update.Error) as e:
        print("update-test: FALLITO (%s): %s (seriale in %s)" % (smoke.ACCEL.upper(), e, args.out))
    finally:
        test.close(keep_flash=not passed)
        with open(os.path.join(args.out, "riassunto.txt"), "w") as f:
            f.write("\n".join(test.steps + ([] if passed else ["FALLITO"])) + "\n")
    if not passed:
        return 1
    print("update-test: passato (%s; seriale in %s)" % (smoke.ACCEL.upper(), args.out))
    return 0


if __name__ == "__main__":
    sys.exit(main())
