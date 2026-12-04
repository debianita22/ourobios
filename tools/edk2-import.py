#!/usr/bin/env python3
# edk2-import.py - il payload EDK2 delle ROM, l'EDK2 di MrChromebox al commit
# dei defconfig con patches/edk2, come il tag stabile di TianoCore con
# patches/tianocore e il package edk2/OuroBiosPkg (docs/edk2-migration.md,
# fasi (b) e (c)): gli stessi sorgenti, file per file.
#
#   tools/edk2-import.py MRCHROMEBOX_GIT            scrive i file nel repository
#   tools/edk2-import.py --check MRCHROMEBOX_GIT    li confronta soltanto
#
# MRCHROMEBOX_GIT e' un clone del repository di MrChromebox, anche parziale
# (--filter=blob:none: i file arrivano dal suo remote), con nella storia il
# tag di TianoCore (EDK2_UPSTREAM_COMMIT di tools/build.sh) e il commit da
# cui viene il payload (--head, se no EDK2_MRCHROMEBOX_COMMIT di
# tools/build.sh): quello di tools/build.sh prepare o edk2-parity va bene
# (work/coreboot/payloads/external/edk2/workspace/mrchromebox), le modifiche
# nella sua cartella non contano. Se la cartella non c'e', il clone si fa
# li' (EDK2_REPO, se no EDK2_MIRROR di tools/build.sh). R e' l'albero di
# quel commit con patches/edk2/series, fatto in un indice a parte:
#   - patches/tianocore/0001-...: i commit di MrChromebox dal tag al commit dei
#     defconfig, poi le patch di patches/edk2/series, ognuno ristretto ai file
#     che restano nell'albero di TianoCore (FUORI qui sotto), con una nota in
#     cima che dice da dove viene; quelli rimasti senza file saltati, e le
#     coppie di CANCELLED (un commit e il suo revert) fuori, con i loro
#     numeri vuoti;
#   - edk2/OuroBiosPkg/<cartella>: le cartelle di UefiPayloadPkg che TianoCore
#     non ha (i moduli di MrChromebox e del progetto: il setup CFR, lo splash,
#     la password, le chiavi di Secure Boot, la schermata di aggiornamento...)
#     e FSDrivers, da R, con i percorsi del package nei loro file; con
#     OTHER_MOVED e gli header di PACKAGE_HEADERS (in Include/);
#   - edk2/OuroBiosPkg/OuroBiosPkg.dec: le dichiarazioni di PACKAGE_DECLS,
#     che escono dai .dec di TianoCore in R e in ogni patch della serie;
#   - edk2/OuroBiosPkg/OuroBiosPkg.dsc.patch e .fdf.patch: il .dsc e l'.fdf di
#     UefiPayloadPkg di R con i percorsi del package, come patch su quelli di
#     TianoCore (edk2_package di tools/build.sh li rifa' da li').
# Prima di scrivere controlla che il tag con la serie dia R in ogni file
# fuori dal package e dalla piattaforma. --check non scrive niente: il tag
# con patches/tianocore del repository deve dare R fuori da FUORI, il
# package e le due patch della piattaforma devono essere quelli di R; esce
# con 1 se no (una patch di patches/edk2 cambiata senza rifare l'import).
#
# Fuori dall'albero di TianoCore, e quindi da patches/tianocore:
#   - le cartelle del package (sopra);
#   - UefiPayloadPkg/NetworkDrivers: i driver di rete di Realtek e ASIX di
#     MrChromebox, binari, solo con NETWORK_PXE_BOOT (0ec988f, "drop" in
#     docs/edk2-migration.md); iPXE e' a parte, lo copia li' il Makefile di
#     coreboot, come CSMWrap in UefiPayloadPkg/LegacyBoot;
#   - le cartelle di LEFT_OUT: moduli di MrChromebox che una patch di
#     patches/edk2 toglie dal payload (i "drop" nel payload di
#     docs/edk2-migration.md): il commit che li aggiunge e la patch che li
#     toglie non prendono un numero in patches/tianocore, e gli altri
#     numeri restano quelli di prima;
#   - LvglPkg e .gitmodules: LvglPkg e' un package a se', clonato da
#     tools/build.sh al commit del submodule di R (LVGLPKG_COMMIT) con
#     patches/lvglpkg;
#   - il .dsc e l'.fdf di UefiPayloadPkg: la piattaforma del package.
import argparse
import os
import re
import shutil
import subprocess
import sys
import tempfile

O = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
PKG = "OuroBiosPkg"
PLATFORM = ("UefiPayloadPkg/UefiPayloadPkg.dsc", "UefiPayloadPkg/UefiPayloadPkg.fdf")
DROPPED = ("UefiPayloadPkg/NetworkDrivers",)
# Cartelle di moduli di MrChromebox che una patch di patches/edk2 (il valore)
# toglie dal payload: fuori dall'albero di TianoCore come DROPPED. R non le
# ha, e il commit che le aggiunge resta senza numero come prima (sopra)
LEFT_OUT = {"UefiPayloadPkg/SdMmcPciGliDxe": "0054",       # 9174049: i controller di Genesys Logic
            "UefiPayloadPkg/SdhciNonPciDxe": "0055"}       # 5342f42: gli SDHCI fuori dal bus PCI
# Cartelle che il tag di TianoCore ha, ma che il package porta intere, come le
# ha R (docs/edk2-migration.md, "package"): PlatformBootManagerLib, la
# politica di boot della piattaforma, e FmpDeviceSmmLib, la scrittura delle
# capsule, fatte in gran parte di commit di MrChromebox e di patch del
# progetto. Escono da patches/tianocore, che per loro non cambia piu' il tag,
# e la piattaforma del package le prende da li'.
# Le patch della serie tengono i numeri di prima (make_series): una rimasta
# senza file lascia il suo vuoto
PACKAGE_MOVED = ("UefiPayloadPkg/Library/PlatformBootManagerLib",
                 # le capsule nel flash di SMMSTORE: le regioni ammesse, gli
                 # slot di vboot, le prove unitarie host (Test/ del package)
                 "UefiPayloadPkg/Library/FmpDeviceSmmLib")
# Commit di MrChromebox che patches/tianocore lascia fuori a coppie: un commit
# e il suo revert, che nei file di TianoCore si annullano (docs/edk2-migration.md,
# "drop"): i loro numeri restano vuoti, perche' le altre patch tengano i loro.
# make_series controlla che si annullino davvero e che nessun commit tra i due
# tocchi i loro file
# Commit di MrChromebox che una patch di patches/edk2 (il valore) annulla con
# un revert, perche' il payload delle board non lo usa (docs/edk2-migration.md,
# "drop"): ne' il commit ne' la patch prendono un numero in patches/tianocore,
# e gli altri numeri restano. make_series controlla che tocchino gli stessi
# file; che si annullino lo dice il confronto finale di R con il tag e la serie
REVERTED = {
    "d7597bba915488d8a32a5569d0b786297c986c46": "0059",  # HS400 Enhanced Strobe, tianocore/0062
    "4373c4738530b0b56e1c34689fb9112521c9b52c": "0060",  # Shell startup, tianocore/0012
}
CANCELLED = (
    ("88b95baf0762129be91e90538f28d6dd2cef75ce",    # AmdPcoSdhciDxe, tianocore/0022
     "6aa87d02100f3d2bf037ffe1bf32728d271d74e2"),   # il suo revert, 0059
    ("bf10b5cd4c31611e0cdb6d352bf9c2d98c3571b8",    # PcdCpuStackGuard, 0048
     "4258973881acd73464343e6a085c463e5360145a"),   # il suo revert, 0057
)
SEPARATE = ("LvglPkg", ".gitmodules")
# Le dichiarazioni che R aggiunge ai .dec di TianoCore e che usano soltanto i
# moduli del package e la sua piattaforma (docs/edk2-migration.md,
# "package"): escono dal .dec di TianoCore, ognuna con le righe di commento
# subito sopra, e vanno in OuroBiosPkg.dec, nella sezione da cui vengono. I
# PCD prendono il token space del package: sono tutti FixedAtBuild, il loro
# valore e' una costante nel codice, il GUID del token space non c'e' nel
# binario. Le patch della serie (make_series) hanno i .dec di ogni commit e
# di ogni patch di patches/edk2 senza quelle righe; una patch rimasta senza
# file lascia il suo numero vuoto. main controlla che nessun file di R fuori
# dal package, dalla piattaforma e da PACKAGE_HEADERS le nomini
PACKAGE_DECLS = {
    "UefiPayloadPkg/UefiPayloadPkg.dec": (
        # lo splash, la lettura di CBFS, la schermata di aggiornamento
        "BootSplashLib", "CbfsLib", "UpdateScreenLib",
        # i file di CBFS come volumi in memoria (CbfsAssetLib, 6f74d6948 di
        # MrChromebox) e il logo da CBFS di CbfsPayloadAssetsDxe (22b432313)
        "CbfsAssetLib", "gUefiPayloadCbfsLogoGuid",
        "gUefiPayloadBootSplashGuid", "gBootSplashConfigFormSetGuid",
        "gFirmwareUpdateFormSetGuid", "gFirmwareUpdateStatusProtocolGuid",
        # le chiavi di Secure Boot di EnrollDefaultKeys
        "gMicrosoftVendorGuid", "gMicrosoftDbxUpdateGuid", "gMicrosoftDbxBaselineGuid",
        "gMicrosoftDbUefi2011Guid", "gMicrosoftDbWin2011Guid", "gMicrosoftDbUefi2023Guid",
        "gMicrosoftDbWinUefi2023Guid", "gMicrosoftKek2011Guid", "gMicrosoftKek2023Guid",
        "gMicrosoftDbOpRomUefi2023Guid", "gMicrosoftPkOem2023Guid",
        "PcdSecureBootDefaultEnable",
        # PlatformGopPolicy
        "gPlatformGOPPolicyGuid",
        # la console seriale del boot manager (non i PCD di iPXE e CSMWrap: il
        # Makefile di coreboot da' i nomi delle loro voci con --pcd
        # gUefiPayloadPkgTokenSpaceGuid.)
        "PcdSerialTerminalPrintEnabled",
        # il setup CFR e le regioni delle capsule
        "PcdCfrSetupMenuPasswordCategory", "PcdCfrSetupMenuGeneralCategory",
        "PcdFmpDeviceSmmAllowedRegions",
        # i lock armati prima di un'immagine che non e' del firmware
        # (ThirdPartyImageLockLib, edk2/0068)
        "gUefiPayloadThirdPartyImageEventGroupGuid"),
    "MdeModulePkg/MdeModulePkg.dec": (
        "gTimeDateSettingsFormSetGuid",),
}
# Gli header di quelle dichiarazioni, nuovi in R: in Include del package
PACKAGE_HEADERS = ("UefiPayloadPkg/Include/Guid/BootSplashConfig.h",
                   "UefiPayloadPkg/Include/Guid/FirmwareUpdateConfig.h",
                   "UefiPayloadPkg/Include/Guid/ThirdPartyImage.h",
                   "UefiPayloadPkg/Include/Library/BootSplashLib.h",
                   "UefiPayloadPkg/Include/Library/CbfsAssetLib.h",
                   "UefiPayloadPkg/Include/Library/CbfsLib.h",
                   "UefiPayloadPkg/Include/Library/CfrHelpersLib.h",
                   "UefiPayloadPkg/Include/Library/UpdateScreenLib.h",
                   "UefiPayloadPkg/Include/Protocol/FirmwareUpdateStatus.h",
                   "MdeModulePkg/Include/Guid/TimeDateSettingsHii.h")
# Cartelle nuove di R fuori da UefiPayloadPkg, nel package con il nome dato:
# il driver dell'ora e della data di MrChromebox (c3aa08f)
OTHER_MOVED = {"MdeModulePkg/Universal/TimeDateSettingsDxe": "TimeDateSettingsDxe"}
TOKEN_SPACE = "gOuroBiosPkgTokenSpaceGuid"
TOKEN_SPACE_GUID = "{ 0xb29ace79, 0xa1db, 0x4d48, { 0x8d, 0xb7, 0x58, 0x8d, 0x3e, 0x8f, 0x21, 0xf4 } }"
TOP_DIRS = ("FSDrivers",)
# Il package: l'inizio del .dec, a cui package_dec aggiunge le dichiarazioni
# di PACKAGE_DECLS (gli altri GUID e PCD i moduli li prendono dai .dec di
# TianoCore, con patches/tianocore)
DEC = """## @file
# OuroBiosPkg: the modules and the platform of the payload of ouroBIOS that
# TianoCore's tree does not have, built against it (docs/edk2-migration.md
# of ouroBIOS, steps (b) and (c)). Declared here: the GUIDs, PCDs and
# library classes that only the package uses (PACKAGE_DECLS of
# tools/edk2-import.py); the modules take the others from TianoCore's
# packages, which patches/tianocore extends.
#
# SPDX-License-Identifier: BSD-2-Clause-Patent
#
##

[Defines]
  DEC_SPECIFICATION              = 0x00010005
  PACKAGE_NAME                   = OuroBiosPkg
  PACKAGE_GUID                   = 2201540D-F8BE-4411-A3BE-5549BE0F5B19
  PACKAGE_VERSION                = 0.1
"""
DEC_NOTE = b", with the declarations that OuroBiosPkg.dec has left out]"
DSC_NOTE = """# OuroBiosPkg: the platform of the payload of ouroBIOS. tools/build.sh of
# ouroBIOS makes it from UefiPayloadPkg.dsc of the edk2 tree it builds
# with and OuroBiosPkg.dsc.patch, which tools/edk2-import.py makes from
# the .dsc of MrChromebox's tree with the patches of ouroBIOS: the same
# settings, the modules of the package in OuroBiosPkg.
#
"""
FDF_NOTE = """# OuroBiosPkg: the flash device of the payload of ouroBIOS, made as its
# .dsc (OuroBiosPkg.dsc).
#
"""
DSC_DEFINES = (
    (r"(  PLATFORM_NAME +=) UefiPayloadPkg", r"\1 OuroBiosPkg"),
    (r"(  PLATFORM_GUID +=) F71608AB-D63D-4491-B744-A99998C8CD96", r"\1 AB7906A6-F812-40C8-ABF4-25E075FF67C3"),
    (r"(  FLASH_DEFINITION +=) UefiPayloadPkg/UefiPayloadPkg\.fdf", r"\1 OuroBiosPkg/OuroBiosPkg.fdf"),
)


class Error(Exception):
    pass


def git(repo, *args, env=None, binary=False, check=True):
    r = subprocess.run(["git", "-C", repo] + list(args), env=env, stdout=subprocess.PIPE,
                       stderr=subprocess.PIPE)
    if check and r.returncode != 0:
        raise Error("git %s: %s" % (" ".join(args[:3]), r.stderr.decode(errors="replace").strip()))
    return r.stdout if binary else r.stdout.decode()


def series(d):
    out = []
    for line in open(os.path.join(O, "patches", d, "series")):
        line = re.sub(r"#.*", "", line).strip()
        if line:
            out.append(line)
    return out


def setting(path, pattern):
    for line in open(os.path.join(O, path)):
        m = re.match(pattern, line)
        if m:
            return m.group(1)
    raise Error("%s: %s non trovato" % (path, pattern))


class Index:
    """Un indice di git a parte nel clone: un albero fatto applicando delle
    patch, senza toccare la cartella del clone."""

    def __init__(self, repo, tmp, name, tree):
        self.repo = repo
        self.env = dict(os.environ, GIT_INDEX_FILE=os.path.join(tmp, "index-" + name))
        git(repo, "read-tree", tree, env=self.env)

    def apply(self, patch, what):
        r = subprocess.run(["git", "-C", self.repo, "apply", "--cached", "--whitespace=nowarn", patch],
                           env=self.env, stdout=subprocess.PIPE, stderr=subprocess.PIPE)
        if r.returncode != 0:
            raise Error("%s non applica: %s" % (what, r.stderr.decode(errors="replace").strip()[:400]))

    def tree(self):
        return git(self.repo, "write-tree", env=self.env).strip()

    def blob(self, path):
        sha = git(self.repo, "ls-files", "-s", "--", path, env=self.env).split()[1]
        return git(self.repo, "cat-file", "blob", sha, binary=True)

    def put(self, path, data):
        """path nell'indice con il contenuto data."""
        r = subprocess.run(["git", "-C", self.repo, "hash-object", "-w", "--stdin"], input=data,
                           stdout=subprocess.PIPE, check=True)
        git(self.repo, "update-index", "--cacheinfo", "100644,%s,%s" % (r.stdout.decode().strip(), path),
            env=self.env)


def entries(repo, tree):
    """path -> (mode, sha) dell'albero, i submodule compresi."""
    out = {}
    for line in git(repo, "ls-tree", "-r", "--full-tree", tree).splitlines():
        meta, path = line.split("\t", 1)
        mode, _, sha = meta.split()
        out[path] = (mode, sha)
    return out


def dirs_of(paths):
    d = set()
    for p in paths:
        while "/" in p:
            p = p.rsplit("/", 1)[0]
            d.add(p)
    return d


def under(path, dirs):
    return any(path == d or path.startswith(d + "/") for d in dirs)


def package_dirs(base, r):
    """Le cartelle nuove di R sotto UefiPayloadPkg, le piu' esterne (quelle
    il cui genitore c'e' nel tag), meno DROPPED; quelle di PACKAGE_MOVED;
    quelle in cima (TOP_DIRS); e quelle di OTHER_MOVED.
    Non quelle di UefiPayloadPkg/Include: i moduli ne prendono gli header
    per le [Includes] di UefiPayloadPkg.dec, restano li', meno quelli di
    PACKAGE_HEADERS, che vanno in Include del package."""
    old = dirs_of(base)
    new = set()
    for p in r:
        if p in base or not p.startswith("UefiPayloadPkg/") or p.startswith("UefiPayloadPkg/Include/"):
            continue
        parts = p.split("/")
        for i in range(2, len(parts)):
            d = "/".join(parts[:i])
            if d not in old:
                new.add(d)
                break
    keep = sorted(d for d in new if not under(d, DROPPED) and not under(d, LEFT_OUT))
    for d in PACKAGE_MOVED:
        if not any(p.startswith(d + "/") for p in r):
            raise Error("PACKAGE_MOVED: %s non c'e' in R" % d)
        keep.append(d)
    for d in TOP_DIRS:
        if any(p.startswith(d + "/") for p in r) and d not in old:
            keep.append(d)
    for d in OTHER_MOVED:
        if d in old or not any(p.startswith(d + "/") for p in r):
            raise Error("OTHER_MOVED: %s non e' una cartella nuova di R" % d)
        keep.append(d)
    return keep


def pkg_path(path):
    """Il percorso nel package di un file di una cartella del package."""
    for d, name in OTHER_MOVED.items():
        if under(path, (d,)):
            return name + path[len(d):]
    if path in PACKAGE_HEADERS:
        return path.split("/", 1)[1]
    if path.startswith("UefiPayloadPkg/"):
        return path[len("UefiPayloadPkg/"):]
    return path


def rewrite(text, dirs):
    """I percorsi delle cartelle del package nei file di testo: UefiPayloadPkg/X
    e FSDrivers/ (all'inizio di un percorso) in OuroBiosPkg/X."""
    for d in sorted(dirs, key=len, reverse=True):
        if d in OTHER_MOVED or d.startswith("UefiPayloadPkg/"):
            text = re.sub(r"(?<![\w/])" + re.escape(d) + r"(?=[/\s|]|$)",
                          PKG + "/" + pkg_path(d), text, flags=re.M)
        else:
            text = re.sub(r"(?<![\w/])" + re.escape(d) + r"/", PKG + "/" + d + "/", text)
    pcds = [n for names in PACKAGE_DECLS.values() for n in names if n.startswith("Pcd")]
    return re.sub(r"\b\w+TokenSpaceGuid\.(%s)\b" % "|".join(pcds), TOKEN_SPACE + r".\1", text)


def decl_name(line):
    """Il nome che una riga di un .dec dichiara, o None."""
    m = re.match(r"\s*(?:\w+\.)?(\w+)\s*[=|]", line)
    return m.group(1) if m and not line.lstrip().startswith("#") else None


def split_dec(text, names):
    """(il .dec senza le dichiarazioni di names, [(sezione, righe)] tolte).
    Con ogni dichiarazione escono le righe di commento subito sopra; una riga
    vuota subito dopo esce se quella prima e' vuota anch'essa."""
    lines = text.split("\r\n")
    gone = set()
    for i, line in enumerate(lines):
        if decl_name(line) in names:
            j = i
            while j > 0 and lines[j - 1].lstrip().startswith("#") and not re.match(r"#{10,}", lines[j - 1]):
                j -= 1
            gone.update(range(j, i + 1))
    out, blocks, section, cur = [], [], None, None
    for i, line in enumerate(lines):
        if line.startswith("["):
            section = line.strip()
        if i in gone:
            if cur is None:
                cur = (section, [])
                blocks.append(cur)
            cur[1].append(line)
            continue
        if cur is not None and not line.strip() and (not out or not out[-1].strip()):
            cur = None
            continue
        cur = None
        out.append(line)
    return "\r\n".join(out), blocks


def package_dec(decs):
    """OuroBiosPkg.dec: le dichiarazioni tolte dai .dec di R (decs: path ->
    testo di R), per sezione, i PCD nel token space del package."""
    sections = {}
    for path in sorted(decs):
        for section, block in split_dec(decs[path], PACKAGE_DECLS[path])[1]:
            sections.setdefault(section, []).append(block)
    order = ["[LibraryClasses]", "[Guids]", "[Protocols]"]
    text = DEC + "\n[Includes]\n  Include\n"
    for section in order + sorted(set(sections) - set(order)):
        if section not in sections and section != "[Guids]":
            continue
        text += "\n" + section + "\n"
        if section == "[Guids]":
            text += "  %s = %s\n" % (TOKEN_SPACE, TOKEN_SPACE_GUID)
        for k, block in enumerate(sections.get(section, [])):
            if k or section == "[Guids]":
                text += "\n"
            text += "\n".join(block) + "\n"
    return crlf(rewrite(text, ()))


def add_package_dec(files):
    """[Packages] con OuroBiosPkg.dec negli .inf del package i cui file nominano
    una dichiarazione o un header spostati (files: path del package -> (mode,
    contenuto), cambiato sul posto)."""
    names = [n for v in PACKAGE_DECLS.values() for n in v]
    heads = [h.split("/Include/", 1)[1] for h in PACKAGE_HEADERS]
    pat = re.compile((r"\b(%s)\b|" % "|".join(names) + "|".join(re.escape(h) for h in heads)).encode())
    for inf in [p for p in files if p.endswith(".inf")]:
        d = os.path.dirname(inf)
        if not any(pat.search(data) for p, (_, data) in files.items()
                   if (p.startswith(d + "/") if d else "/" not in p) and b"\0" not in data):
            continue
        mode, data = files[inf]
        text = data.decode("utf-8", errors="surrogateescape")
        m = re.search(r"^\[Packages\][^\r\n]*\r?\n((?:[ \t]*[^\[\s][^\r\n]*\r?\n|[ \t]*\r?\n)*)", text, re.M)
        if not m:
            raise Error("%s: nomina dichiarazioni spostate in %s.dec e non ha [Packages]" % (inf, PKG))
        body = m.group(1)
        last = [l for l in re.finditer(r"^([ \t]*)\S[^\r\n]*(\r?\n)", body, re.M) if not l.group(0).lstrip().startswith("#")][-1]
        at = m.start(1) + last.end()
        text = text[:at] + last.group(1) + "%s/%s.dec" % (PKG, PKG) + last.group(2) + text[at:]
        files[inf] = (mode, text.encode("utf-8", errors="surrogateescape"))


def crlf(text):
    return text.replace("\r\n", "\n").replace("\n", "\r\n")


def platform_file(text, dirs, what):
    """Il .dsc o l'.fdf di R come file del package."""
    text = rewrite(text, dirs)
    if what == "dsc":
        for a, b in DSC_DEFINES:
            text, k = re.subn(a, b, text, count=1, flags=re.M)
            if k != 1:
                raise Error("UefiPayloadPkg.dsc di R: %s non trovato" % a)
    first, rest = text.split("\r\n", 1)
    if first != "## @file":
        raise Error("UefiPayloadPkg.%s di R: non comincia con ## @file" % what)
    return first + "\r\n" + crlf(DSC_NOTE if what == "dsc" else FDF_NOTE) + rest


def unified(tmp, name, old, new):
    """La patch di old in new, con a/NAME e b/NAME (git apply -p1 nella
    cartella del file)."""
    d = tempfile.mkdtemp(dir=tmp)
    for side, data in (("a", old), ("b", new)):
        os.makedirs(os.path.join(d, side))
        with open(os.path.join(d, side, name), "wb") as f:
            f.write(data)
    r = subprocess.run(["git", "diff", "--no-index", "--no-color", "--no-prefix", "-U3",
                        "a/" + name, "b/" + name], cwd=d, stdout=subprocess.PIPE, stderr=subprocess.PIPE)
    if r.returncode not in (0, 1):
        raise Error("git diff --no-index: %s" % r.stderr.decode(errors="replace").strip())
    out = r.stdout
    # solo ---, +++ e le parti: la patch e' di un file che tools/build.sh
    # copia dall'albero, non di un file di git
    return out[out.index(b"\n--- ") + 1:]


def note_after_headers(mail, note):
    """La nota in cima al messaggio di una mail di format-patch, dopo le
    intestazioni."""
    i = mail.index(b"\nSubject: ")
    j = mail.index(b"\n\n", i)
    return mail[:j + 2] + note + b"\n\n" + mail[j + 2:]


def restrict_mail(data, out):
    """Una mail di patches/edk2 senza i blocchi dei file di out(path): None se
    non resta niente, se no (mail, i file tolti)."""
    m = re.search(rb"\ndiff --git ", data)
    head, body = data[:m.start() + 1], data[m.start() + 1:]
    sig = b""
    m2 = re.search(rb"\n-- \n[0-9.]+\n*$", body)
    if m2:
        body, sig = body[:m2.start() + 1], body[m2.start() + 1:]
    keep, dropped = [], []
    for b in re.split(rb"(?=^diff --git )", body, flags=re.M):
        if not b.strip():
            continue
        path = re.match(rb"diff --git a/(\S+) ", b).group(1).decode()
        if out(path):
            dropped.append(path)
        else:
            keep.append(b)
    if not keep:
        return None
    if dropped:
        # la statistica dei file non e' piu' quella
        head = re.sub(rb"\n---\n.*\Z", b"\n---\n", head, flags=re.S)
    return head + b"".join(keep) + sig, dropped


def dec_diff(tmp, path, old, new):
    """Il blocco di una mail per il .dec path da old a new (testi)."""
    d = tempfile.mkdtemp(dir=tmp)
    for side, text in (("a", old), ("b", new)):
        full = os.path.join(d, side, path)
        os.makedirs(os.path.dirname(full))
        with open(full, "wb") as f:
            f.write(text.encode("utf-8", errors="surrogateescape"))
    r = subprocess.run(["git", "diff", "--no-index", "--no-color", "--no-prefix", "--full-index", "-U3",
                        "a/" + path, "b/" + path], cwd=d, stdout=subprocess.PIPE, stderr=subprocess.PIPE)
    if r.returncode != 1:
        raise Error("git diff --no-index di %s: %s" % (path, r.stderr.decode(errors="replace").strip()))
    return r.stdout


def filter_decs(tmp, data, texts):
    """Una mail senza le dichiarazioni di PACKAGE_DECLS nei suoi .dec: texts(path)
    da' il .dec prima e dopo la mail. None se non resta niente, se no (mail,
    True se un .dec e' cambiato)."""
    m = re.search(rb"\ndiff --git ", data)
    head, body = data[:m.start() + 1], data[m.start() + 1:]
    sig = b""
    m2 = re.search(rb"\n-- \n[0-9.]+\n*$", body)
    if m2:
        body, sig = body[:m2.start() + 1], body[m2.start() + 1:]
    keep, changed, restat = [], False, False
    for b in re.split(rb"(?=^diff --git )", body, flags=re.M):
        if not b.strip():
            continue
        path = re.match(rb"diff --git a/(\S+) ", b).group(1).decode()
        if path not in PACKAGE_DECLS:
            keep.append(b)
            continue
        before, after = texts(path)
        old, gone_old = split_dec(before.decode("utf-8", errors="surrogateescape"), PACKAGE_DECLS[path])
        new, gone_new = split_dec(after.decode("utf-8", errors="surrogateescape"), PACKAGE_DECLS[path])
        regen = dec_diff(tmp, path, old, new) if old != new else b""
        if regen != b:
            restat = True
        if gone_old != gone_new:
            changed = True
        if regen:
            keep.append(regen)
    if not keep:
        return None
    if restat:
        head = re.sub(rb"\n---\n.*\Z", b"\n---\n", head, flags=re.S)
    return head + b"".join(keep) + sig, changed


def check_cancelled(mrc, commits, pathspec):
    """Le coppie di CANCELLED: tutte e due tra i commit della serie, nei file
    di TianoCore gli stessi file, che dopo il revert sono come prima del
    commit, e nessun commit in mezzo li tocca. Torna l'insieme dei commit."""
    out = set()
    for a, b in CANCELLED:
        if a not in commits or b not in commits or commits.index(a) > commits.index(b):
            raise Error("CANCELLED: %s e %s non sono, in quest'ordine, tra i commit di MrChromebox" % (
                a[:12], b[:12]))
        files = git(mrc, "diff-tree", "--no-commit-id", "--name-only", "-r", a, *pathspec).split()
        if sorted(files) != sorted(git(mrc, "diff-tree", "--no-commit-id", "--name-only", "-r", b,
                                       *pathspec).split()):
            raise Error("CANCELLED: %s e %s non toccano gli stessi file" % (a[:12], b[:12]))
        if files and git(mrc, "diff", "--name-only", a + "^", b, "--", *files).strip():
            raise Error("CANCELLED: %s non annulla %s" % (b[:12], a[:12]))
        between = commits[commits.index(a) + 1:commits.index(b)]
        for c in between:
            if files and git(mrc, "diff-tree", "--no-commit-id", "--name-only", "-r", c, "--", *files).split():
                raise Error("CANCELLED: %s tocca i file di %s prima del suo revert" % (c[:12], a[:12]))
        out |= {a, b}
    return out


def make_series(mrc, tmp, base, head, excl, out):
    """patches/tianocore in out: torna [(nome, origine)]. I numeri sono quelli
    che le patch avrebbero senza PACKAGE_MOVED: una patch che ha file solo
    nelle cartelle spostate nel package, o una coppia di CANCELLED, lascia il
    suo numero vuoto, cosi' le altre non cambiano nome."""
    pathspec = ["--", "."] + [":(exclude)%s" % p for p in excl]
    numbered = [p for p in excl if p not in PACKAGE_MOVED and p not in OTHER_MOVED and p not in PACKAGE_HEADERS]
    pathspec_numbered = ["--", "."] + [":(exclude)%s" % p for p in numbered]
    made = []
    n = 0
    commits = git(mrc, "rev-list", "--reverse", "--topo-order", "%s..%s" % (base, head)).split()
    cancelled = check_cancelled(mrc, commits, pathspec)
    for c, num in REVERTED.items():
        if c not in commits:
            raise Error("REVERTED: %s non e' tra i commit di MrChromebox" % c[:12])
        name = [s for s in series("edk2") if s.startswith(num + "-")]
        if len(name) != 1:
            raise Error("REVERTED: nessuna patch %s in patches/edk2/series per %s" % (num, c[:12]))
        with open(os.path.join(O, "patches", "edk2", name[0]), "rb") as f:
            pfiles = sorted(set(re.findall(rb"^diff --git a/(\S+) ", f.read(), re.M)))
        cfiles = sorted(f.encode() for f in git(mrc, "diff-tree", "--no-commit-id", "--name-only", "-r",
                                                  c).split())
        if pfiles != cfiles:
            raise Error("REVERTED: patches/edk2/%s non tocca i file di %s" % (num, c[:12]))
        cancelled.add(c)
    for c in commits:
        if not git(mrc, "diff-tree", "--no-commit-id", "--name-only", "-r", c, *pathspec_numbered).split():
            continue
        if c in cancelled or not git(mrc, "diff-tree", "--no-commit-id", "--name-only", "-r", c,
                                     *pathspec).split():
            # il numero resta vuoto
            n += 1
            continue
        all_files = git(mrc, "diff-tree", "--no-commit-id", "--name-only", "-r", c).split()
        n += 1
        path = git(mrc, "format-patch", "-1", "-N", "--zero-commit", "--no-signature", "--no-renames",
                   "--full-index", "--start-number", str(n), "-o", out, c, *pathspec).strip()
        note = ("[ouroBIOS: commit %s of MrChromebox's edk2%s]" % (
            c[:12], where_left([f for f in all_files if under(f, excl) or f in excl], excl))).encode()
        with open(path, "rb") as f:
            data = f.read()
        os.unlink(path)
        r = filter_decs(tmp, data, lambda p: (git(mrc, "cat-file", "blob", "%s^:%s" % (c, p), binary=True),
                                              git(mrc, "cat-file", "blob", "%s:%s" % (c, p), binary=True)))
        if r is None:
            # solo dichiarazioni che sono in OuroBiosPkg.dec: il numero resta vuoto
            continue
        data, decs = r
        if decs:
            note = note[:-1] + DEC_NOTE
        with open(path, "wb") as f:
            f.write(note_after_headers(data, wrap(note)))
        made.append((os.path.basename(path), "MrChromebox %s" % c[:12]))
    state = Index(mrc, tmp, "s", head)
    for name in series("edk2"):
        patch = os.path.join(O, "patches", "edk2", name)
        with open(patch, "rb") as f:
            data = f.read()
        texts = {}
        for p in set(re.findall(rb"^diff --git a/(\S+) ", data, re.M)):
            if p.decode() in PACKAGE_DECLS:
                texts[p.decode()] = [state.blob(p.decode())]
        state.apply(patch, "patches/edk2/" + name)
        for p in texts:
            texts[p].append(state.blob(p))
        if restrict_mail(data, lambda p: under(p, numbered) or p in numbered) is None:
            continue
        n += 1
        if name[:4] in REVERTED.values():
            # il revert di un commit di REVERTED: il numero resta vuoto
            continue
        r = restrict_mail(data, lambda p: under(p, excl) or p in excl)
        if r is None:
            # tutta in PACKAGE_MOVED: il numero resta vuoto
            continue
        data, dropped = r
        r = filter_decs(tmp, data, lambda p: tuple(texts[p]))
        if r is None:
            continue
        data, decs = r
        note = ("[ouroBIOS: patches/edk2/%s%s]" % (name[:4], where_left(dropped, excl))).encode()
        if decs:
            note = note[:-1] + DEC_NOTE
        data = note_after_headers(data, wrap(note))
        out_name = "%04d-%s" % (n, name.split("-", 1)[1])
        with open(os.path.join(out, out_name), "wb") as f:
            f.write(data)
        made.append((out_name, "patches/edk2/%s" % name[:4]))
    with open(os.path.join(out, "series"), "w") as f:
        f.write("# TianoCore EDK II (EDK2_UPSTREAM_TAG of tools/build.sh) as the payload of\n"
                "# the ROMs: tools/edk2-import.py makes the series, patches/README.md says\n"
                "# what it is. Each patch says where it comes from in its first line.\n")
        for name, _ in made:
            f.write(name + "\n")
    return made


def where_left(paths, excl):
    """Dove sono i file di una patch che patches/tianocore non ha."""
    if not paths:
        return ", as it is"
    pkg = [p for p in paths if not under(p, DROPPED) and not under(p, SEPARATE) and not under(p, LEFT_OUT)]
    moved = [p for p in pkg if under(p, PACKAGE_MOVED)]
    parts = []
    if pkg:
        parts.append("%d in edk2/OuroBiosPkg" % len(pkg) + (
            " (%d in a directory of TianoCore's that the package carries whole)" % len(moved)
            if moved else ""))
    if any(under(p, SEPARATE) for p in paths):
        parts.append("LvglPkg on its own")
    if any(under(p, DROPPED) for p in paths):
        parts.append("the network drivers of Realtek and ASIX left out")
    for d, patch in sorted(LEFT_OUT.items()):
        if any(under(p, (d,)) for p in paths):
            parts.append("%s left out of the payload (patches/edk2/%s)" % (d.rsplit("/", 1)[1], patch))
    return (", without the files that TianoCore's tree does not have (tools/edk2-import.py): %s"
            % ", ".join(parts))


def wrap(text, width=72):
    words, lines, cur = text.split(b" "), [], b""
    for w in words:
        if cur and len(cur) + 1 + len(w) > width:
            lines.append(cur)
            cur = w
        else:
            cur = cur + b" " + w if cur else w
    lines.append(cur)
    return b"\n".join(lines)


def package_files(mrc, r_entries, dirs, decs):
    """path del package -> (mode, contenuto) da R; decs: i .dec di
    PACKAGE_DECLS in R."""
    out = {}
    for path, (mode, sha) in r_entries.items():
        if not under(path, dirs) and path not in PACKAGE_HEADERS:
            continue
        if mode == "160000":
            raise Error("%s: un submodule in una cartella del package" % path)
        data = git(mrc, "cat-file", "blob", sha, binary=True)
        if b"\0" not in data:
            data = rewrite(data.decode("utf-8", errors="surrogateescape"), dirs).encode(
                "utf-8", errors="surrogateescape")
        out[pkg_path(path)] = (mode, data)
    for h in PACKAGE_HEADERS:
        if h not in r_entries:
            raise Error("PACKAGE_HEADERS: %s non c'e' in R" % h)
    add_package_dec(out)
    out[PKG + ".dec"] = ("100644", package_dec(decs).encode())
    return out


def check_package_decls(mrc, base, base_entries, r_tree, decs, dirs):
    """Le dichiarazioni di PACKAGE_DECLS: nei .dec di R e non in quelli del
    tag, e nominate (loro o i loro header) solo dai file del package, dalla
    piattaforma e dagli header di PACKAGE_HEADERS. Si cercano nei file che R
    cambia rispetto al tag: un file uguale a quello del tag non le conosce."""
    names = [n for v in PACKAGE_DECLS.values() for n in v]
    for path, text in decs.items():
        have = {decl_name(l) for l in text.split("\r\n")}
        old = {decl_name(l) for l in git(mrc, "cat-file", "blob", base_entries[path][1]).splitlines()}
        for n in PACKAGE_DECLS[path]:
            if n not in have:
                raise Error("PACKAGE_DECLS: %s non e' dichiarato in %s di R" % (n, path))
            if n in old:
                raise Error("PACKAGE_DECLS: %s e' gia' in %s del tag" % (n, path))
    changed = [p for p in git(mrc, "diff", "--name-only", base, r_tree).splitlines()
               if not under(p, dirs) and p not in PACKAGE_HEADERS and p not in PLATFORM
               and p not in PACKAGE_DECLS and not under(p, DROPPED) and not under(p, LEFT_OUT)
               and not under(p, SEPARATE)]
    heads = [h.split("/Include/", 1)[1] for h in PACKAGE_HEADERS]
    hits = []
    for args in (["-w", "-E", "|".join(names)], ["-F"] + [x for h in heads for x in ("-e", h)]):
        r = subprocess.run(["git", "-C", mrc, "grep", "-l", "-I"] + args + [r_tree, "--"] + changed,
                           stdout=subprocess.PIPE, stderr=subprocess.PIPE)
        if r.returncode > 1:
            raise Error("git grep: %s" % r.stderr.decode(errors="replace").strip())
        hits += r.stdout.decode().split()
    if hits:
        raise Error("PACKAGE_DECLS: nominate fuori dal package in %s" % " ".join(
            sorted({h.split(":", 1)[1] for h in hits})))


def compare_trees(mrc, a, b, excl, what):
    diff = git(mrc, "diff-tree", "-r", "--name-status", a, b, "--", ".",
               *[":(exclude)%s" % p for p in excl]).strip()
    if diff:
        raise Error("%s: diverso da R in %d file, fuori dal package e dalla piattaforma:\n%s" % (
            what, len(diff.splitlines()), "\n".join(diff.splitlines()[:20])))


def main():
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("mrc", help="clone del repository di MrChromebox")
    ap.add_argument("--check", action="store_true", help="confronta soltanto, non scrive")
    ap.add_argument("--head", help="il commit di MrChromebox (EDK2_MRCHROMEBOX_COMMIT)")
    args = ap.parse_args()
    mrc = os.path.abspath(args.mrc)
    base = setting("tools/build.sh", r'^EDK2_UPSTREAM_COMMIT="([0-9a-f]{40})"$')
    head = args.head or setting("tools/build.sh", r'^EDK2_MRCHROMEBOX_COMMIT="([0-9a-f]{40})"$')
    if not os.path.isdir(mrc):
        for url in (setting("tools/build.sh", r'^EDK2_REPO="(\S+)"$'), setting("tools/build.sh", r'^EDK2_MIRROR="(\S+)"$')):
            print("clone di %s in %s" % (url, mrc))
            r = subprocess.run(["git", "clone", "-q", "--filter=blob:none", "--no-checkout", url, mrc],
                               env=dict(os.environ, GIT_TERMINAL_PROMPT="0"))
            if r.returncode == 0:
                break
            shutil.rmtree(mrc, ignore_errors=True)
        else:
            raise Error("il clone dell'EDK2 di MrChromebox non riesce")
    if subprocess.run(["git", "-C", mrc, "cat-file", "-e", head + "^{commit}"], stderr=subprocess.DEVNULL).returncode:
        # un commit tolto dal ramo di MrChromebox: dal mirror del progetto,
        # per il suo tag pin-<12 cifre> (come pinned_commit di tools/build.sh)
        mirror = setting("tools/build.sh", r'^EDK2_MIRROR="(\S+)"$')
        subprocess.run(["git", "-C", mrc, "fetch", "-q", "--filter=blob:none", mirror,
                        "+refs/tags/pin-%s:refs/tags/pin-%s" % (head[:12], head[:12])],
                       env=dict(os.environ, GIT_TERMINAL_PROMPT="0"))
    for c in (base, head):
        git(mrc, "cat-file", "-e", c + "^{commit}")
    if git(mrc, "merge-base", base, head).strip() != base:
        # la serie e il package si fanno dai commit di MrChromebox dopo il tag:
        # il tag di TianoCore e' quello da cui parte il suo ramo, e si sposta
        # con EDK2_MRCHROMEBOX_COMMIT (docs/edk2-migration.md, edk2-stable202611)
        raise Error("EDK2_UPSTREAM_COMMIT %s non e' un antenato di %s: il tag di TianoCore deve essere "
                    "quello da cui parte il ramo di MrChromebox, e si sposta con EDK2_MRCHROMEBOX_COMMIT"
                    % (base[:12], head[:12]))
    tmp = tempfile.mkdtemp(prefix="edk2-import-")
    try:
        # R: il commit dei defconfig con patches/edk2
        idx = Index(mrc, tmp, "r", head)
        for name in series("edk2"):
            idx.apply(os.path.join(O, "patches", "edk2", name), "patches/edk2/" + name)
        r_tree = idx.tree()
        base_entries, r_entries = entries(mrc, base), entries(mrc, r_tree)
        # LvglPkg, un package a se': il commit di tools/build.sh deve essere
        # quello del submodule di R
        lvgl = setting("tools/build.sh", r'^LVGLPKG_COMMIT="([0-9a-f]{40})"$')
        if r_entries.get("LvglPkg", ("", ""))[1] != lvgl:
            raise Error("LVGLPKG_COMMIT di tools/build.sh e' %s, il submodule LvglPkg di %s e' %s" % (
                lvgl[:12], head[:12], r_entries.get("LvglPkg", ("", "nessuno"))[1][:12]))
        dirs = package_dirs(base_entries, r_entries)
        excl = sorted(set(dirs) | set(DROPPED) | set(LEFT_OUT) | set(SEPARATE) | set(PLATFORM)
                      | set(PACKAGE_HEADERS))
        print("R %s (%s + %d patch di patches/edk2): %d file, package: %s" % (
            r_tree[:12], head[:12], len(series("edk2")), len(r_entries), " ".join(pkg_path(d) for d in dirs)))
        decs = {p: git(mrc, "cat-file", "blob", r_entries[p][1]).replace("\r\n", "\n").replace("\n", "\r\n")
                for p in PACKAGE_DECLS}
        check_package_decls(mrc, base, base_entries, r_tree, decs, dirs)
        pkg = package_files(mrc, r_entries, dirs, decs)
        # R': R con i .dec senza le dichiarazioni del package, l'albero che il
        # tag con patches/tianocore deve dare fuori dal package
        for p, text in decs.items():
            idx.put(p, split_dec(text, PACKAGE_DECLS[p])[0].encode())
        r_tree = idx.tree()
        plat = {}
        for p in PLATFORM:
            ext = p.rsplit(".", 1)[1]
            old = git(mrc, "cat-file", "blob", base_entries[p][1], binary=True)
            new = platform_file(git(mrc, "cat-file", "blob", r_entries[p][1], binary=True).decode(),
                                dirs, ext).encode()
            plat[ext] = (old, new)

        if args.check:
            idx = Index(mrc, tmp, "t", base)
            names = series("tianocore")
            for name in names:
                idx.apply(os.path.join(O, "patches", "tianocore", name), "patches/tianocore/" + name)
            compare_trees(mrc, r_tree, idx.tree(), excl, "il tag con patches/tianocore")
            print("  ok  %s con le %d patch di patches/tianocore e' R fuori dal package e dalla piattaforma"
                  % (base[:12], len(names)))
            print("  ok  LvglPkg %s, il submodule di R" % lvgl[:12])
            have = {}
            root = os.path.join(O, "edk2", PKG)
            for d, _, files in os.walk(root):
                for f in files:
                    full = os.path.join(d, f)
                    rel = os.path.relpath(full, root)
                    if rel in ("OuroBiosPkg.dsc.patch", "OuroBiosPkg.fdf.patch"):
                        continue
                    with open(full, "rb") as fh:
                        have[rel] = fh.read()
            bad = sorted(p for p in set(have) | set(pkg) if have.get(p) != pkg.get(p, (None, None))[1])
            if bad:
                raise Error("edk2/%s: %d file diversi da R: %s" % (PKG, len(bad), " ".join(bad[:10])))
            print("  ok  edk2/%s: i %d file del package sono quelli di R" % (PKG, len(pkg)))
            for ext, (old, new) in plat.items():
                d = tempfile.mkdtemp(dir=tmp)
                f = os.path.join(d, "%s.%s" % (PKG, ext))
                with open(f, "wb") as fh:
                    fh.write(old)
                r = subprocess.run(["git", "apply", "-p1", os.path.join(root, "%s.%s.patch" % (PKG, ext))],
                                   cwd=d, stdout=subprocess.PIPE, stderr=subprocess.PIPE)
                if r.returncode != 0:
                    raise Error("%s.%s.patch non applica a UefiPayloadPkg.%s del tag: %s" % (
                        PKG, ext, ext, r.stderr.decode(errors="replace").strip()))
                with open(f, "rb") as fh:
                    if fh.read() != new:
                        raise Error("%s.%s.patch: il .%s che da' non e' quello di R" % (PKG, ext, ext))
                print("  ok  %s.%s.patch da' il .%s di R" % (PKG, ext, ext))
            return 0

        out = os.path.join(tmp, "tianocore")
        os.makedirs(out)
        made = make_series(mrc, tmp, base, head, excl, out)
        idx = Index(mrc, tmp, "n", base)
        for name, _ in made:
            idx.apply(os.path.join(out, name), name)
        compare_trees(mrc, r_tree, idx.tree(), excl, "il tag con la serie nuova")
        print("  ok  %s con le %d patch nuove e' R fuori dal package e dalla piattaforma" % (base[:12], len(made)))

        dst = os.path.join(O, "patches", "tianocore")
        shutil.rmtree(dst)
        shutil.copytree(out, dst)
        root = os.path.join(O, "edk2", PKG)
        shutil.rmtree(root)
        os.makedirs(root)
        for rel, (mode, data) in sorted(pkg.items()):
            full = os.path.join(root, rel)
            os.makedirs(os.path.dirname(full), exist_ok=True)
            with open(full, "wb") as f:
                f.write(data)
            os.chmod(full, 0o755 if mode == "100755" else 0o644)
        for ext, (old, new) in plat.items():
            with open(os.path.join(root, "%s.%s.patch" % (PKG, ext)), "wb") as f:
                f.write(unified(tmp, "%s.%s" % (PKG, ext), old, new))
        mrc_n = sum(1 for _, o in made if o.startswith("MrChromebox"))
        print("  patches/tianocore: %d patch, %d di MrChromebox e %d di patches/edk2" % (
            len(made), mrc_n, len(made) - mrc_n))
        print("  edk2/%s: %d file, %s.dsc.patch, %s.fdf.patch" % (PKG, len(pkg), PKG, PKG))
        for name, origin in made:
            print("    %s  %s" % (name, origin))
        return 0
    finally:
        shutil.rmtree(tmp, ignore_errors=True)


if __name__ == "__main__":
    try:
        sys.exit(main())
    except Error as e:
        print("edk2-import: %s" % e, file=sys.stderr)
        sys.exit(1)
