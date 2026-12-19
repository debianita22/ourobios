#!/bin/bash
# build.sh - le ROM coreboot di ouroBIOS, una board alla volta (boards/):
# il ThinkPad W541, varianti "mrc" (RAM init con mrc.bin) e "nri" (RAM init
# nativa di coreboot), e il ThinkCentre M920x, variante "fsp" (FSP-M di
# Intel). Lo stesso script a mano e nella CI (.github/workflows/build.yml e
# check.yml).
#
#   tools/build.sh [opzioni] [comando ...]
#
# Comandi (default: prepare toolchain roms):
#   prepare        coreboot al commit pinnato (solo quel commit), i submodule
#                  che servono dai mirror GitHub, le patch di patches/series,
#                  i blob di ogni board controllati con i loro SHA256SUMS
#                  nella cartella della board nell'albero (w541/, m920x/:
#                  e' li' che li cercano i defconfig) e la chiave Optimus
#                  dove la include il DSDT; l'EDK2 dei defconfig: TianoCore
#                  al tag con patches/tianocore/series, il package
#                  edk2/OuroBiosPkg e LvglPkg con patches/lvglpkg/series
#                  (EDK2_PACKAGE_CONFIG), o l'EDK2 di MrChromebox al loro
#                  commit con patches/edk2/series e il submodule LvglPkg con
#                  patches/lvglpkg/series; in LvglPkg, LVGL a LVGL_COMMIT
#   toolchain      il crossgcc di coreboot: i386 con Ada (libgfxinit), iasl e
#                  nasm. La prima volta 30-60 minuti, poi resta in
#                  util/crossgcc/xgcc dell'albero (e nella cache della CI)
#   config         solo il .config di ogni variante, con il controllo che
#                  nessuna riga del defconfig sia andata persa
#   roms           .config, build, tools/verify-rom.sh, file in dist/; con
#                  la chiave in CAPSULE_SIGNING_KEY anche la capsula firmata
#                  e il .cab di ogni variante, e i metadati firmati del
#                  remote fwupd (docs/update.md). Gli slot RW di vboot si
#                  firmano con la chiave in VBOOT_SIGNING_KEY (docs/vboot.md);
#                  senza, con le chiavi di prova di vboot: build di prova.
#                  EDK2 (con iPXE dentro) si compila una volta: il payload
#                  della prima variante vale anche per l'altra (before_build)
#   repro          dopo roms: CSMWrap e ogni variante (coreboot, e EDK2 con
#                  iPXE una volta, come roms) costruiti di nuovo da capo,
#                  confrontati bit a bit con quelli di prepare e di roms in
#                  dist/; uguali, o le regioni e i file CBFS diversi
#   menu           dopo roms, il menu di setup di ogni variante, costruito
#                  sull'host da tools/cfr-dump.sh come il ramstage lo scrive
#                  (il record CFR) e controllato: ogni opzione in una scheda
#                  sola, e nel menu ogni opzione che i sorgenti dichiarano.
#                  Il record e l'albero del menu in WORK/menu-<variante>
#   smoke          dopo roms, la prova di fumo del payload: per ogni variante
#                  una ROM coreboot per QEMU q35 con lo stesso UEFIPAYLOAD.fd
#                  (EDK2 non si ricompila), avviata in QEMU da
#                  tools/qemu-smoke.py: il payload parte, il setup si apre e
#                  risponde ai tasti; le variabili in SMMSTORE, iPXE e
#                  CSMWrap da BootNext, scritte da tools/efi/setvar.c come
#                  dal setvar della Shell; i servizi runtime funzionano anche
#                  spostati come li sposta boot.efi di macOS senza
#                  AvoidRuntimeDefrag (tools/efi/rt-reloc-test.c); l'ESRT
#                  e Secure Boot (tools/efi/secure-boot-test.c); il TPM 1.2
#                  di swtpm con le misure di coreboot e del payload, il log
#                  rifatto contro i PCR (tools/efi/tpm-pcr-test.c). Schermate
#                  e seriale in WORK/smoke-<variante>. Una variante con il
#                  payload, byte per byte, di una gia' provata rifa' solo
#                  l'ESRT e Secure Boot, con la sua ROM q35. Poi, per la
#                  prima variante del W541, una seconda ROM a 2880x1620, la
#                  risoluzione del pannello 3K con gfx_fb_limit: solo il
#                  setup, in WORK/smoke-<variante>-2880x1620
#   update-test    la prova dell'aggiornamento con le capsule (vboot A/B) in
#                  QEMU q35, tools/qemu-update.py: un payload EDK2 DEBUG con
#                  le patch del progetto, che si fida di una chiave creata per
#                  la prova; quattro ROM per q35 con vboot a due slot (A, B,
#                  C e D, che ha anche lo schermo per il setup), costruite in
#                  un worktree dell'albero con patches/test/q35-update-test.patch;
#                  le loro capsule, fatte come quelle delle release, una
#                  di B senza RW_MRC_CACHE, come quelle del M920x, e due di B
#                  che il payload deve rifiutare senza scrivere (SMMSTORE
#                  nel manifest, uno slot solo). Le ROM del W541 non
#                  c'entrano. Seriale in WORK/update-test/out
#   edk2-unit-test le prove unitarie del payload sull'host (UnitTestFrameworkPkg
#                  di EDK2 con cmocka): UefiPayloadPkgHostTest, cioe'
#                  FmpDeviceSmmLib (il manifest delle capsule, le regioni che
#                  un aggiornamento puo' scrivere, i due slot di vboot, i
#                  tentativi sul flash), nell'albero di EDK2 di prepare.
#                  Esito in WORK/edk2-unit-test
#   coreboot-unit-test le prove unitarie di coreboot che il progetto
#                  aggiunge o cambia, sull'host (tests/ di coreboot, con
#                  cmocka 2.0.5, del sistema o di 3rdparty/cmocka): il
#                  lettore dello store delle variabili (drivers/efi), le
#                  decisioni del lock delle opzioni di SMMSTORE, con e
#                  senza SMMSTORE_OPTION_LOCK_ALL, e il decoder dei profili
#                  XMP (device/dram, patch 0275). Nell'albero di prepare
#   edk2-upstream  il passaggio a EDK II di TianoCore: il payload di
#                  EDK2_UPSTREAM_TAG senza patch in una ROM per QEMU q35 (e
#                  in una seconda con SECURE_BOOT_ENABLE), poi in una terza
#                  dal package del progetto (edk2/OuroBiosPkg con
#                  patches/tianocore e LvglPkg, come le board), e i passi
#                  della prova di fumo che non chiedono il setup del progetto
#                  (tools/qemu-smoke.py --upstream); le lacune note in
#                  EDK2_UPSTREAM_GAPS e EDK2_PACKAGE_GAPS. Esito in
#                  WORK/edk2-upstream; mai in una release
#   edk2-parity    per la prima variante di ogni board di --board il payload
#                  dall'EDK2 dei defconfig e lo stesso dall'altro (il package
#                  su TianoCore, EDK2_PACKAGE_CONFIG, o l'EDK2 di MrChromebox
#                  da cui viene, EDK2_MRCHROMEBOX_COMMIT), con le stesse
#                  opzioni: devono essere uguali byte per byte, se no
#                  tools/fv-diff.py dice i moduli diversi. Le ROM in
#                  build-<variante> e build-<variante>-<l'altro> dell'albero
#   keys           controlla le chiavi di firma dell'ambiente (CAPSULE_SIGNING_KEY,
#                  VBOOT_SIGNING_KEY) senza build: con --release devono esserci
#   toolchain-key  stampa la chiave della cache del crossgcc (build.yml)
#
# Opzioni:
#   --board B       la board, ripetibile, o all (default: w541): le sue
#                   varianti, la mappa, i blob e i nomi in boards/B/board.sh.
#                   prepare prepara l'albero per tutte le board. Con una
#                   versione di release (vX.Y.Z, -rcN), all lascia fuori le
#                   board che arrivano dopo (BOARD_SINCE: il M920x dalla
#                   v1.4.0), e --release non le costruisce
#   --variant V     una variante delle board scelte (mrc, nri; fsp),
#                   ripetibile (default: tutte)
#   --version V     nella versione di coreboot e nei nomi dei file (default:
#                   dev-<commit corto di questo repository>)
#   --toolchain T   crossgcc (default, l'unico per le release) oppure host:
#                   gcc e GNAT del sistema, della stessa versione, piu' iasl e
#                   nasm. Solo per prove: la ROM dice ANY_TOOLCHAIN nel .config
#   --with NOME     applica anche patches/optional/NOME.patch; il nome finisce
#                   nella versione e nei file (+NOME). Mai in una release
#   --release       build da pubblicare: solo crossgcc, niente --with, e
#                   verify-rom.sh --release (build.yml); con una versione
#                   vX.Y.Z anche la capsula, che vuole la chiave
#   --work DIR      cartella di lavoro (default: work/ in questo repository)
#   --dist DIR      i file finali (default: dist/ in questo repository)
#   --jobs N        default: nproc
#
# Ogni ROM e' un'immagine completa del flash della board. Sul W541 12 MiB
# (chip da 8 MiB + chip da 4 MiB), con la mappa di configs/w541.fmd: IFD, GbE e ME di blobs/ nei
# primi 5 MiB (identici a legacy/coreboot-4.22/coreboot.rom), poi le regioni
# scritte a ogni avvio (training della RAM, variabili UEFI, VPD, registro,
# dati di vboot), vuote, nel chip da 8 MiB; i due slot RW di vboot (A a
# cavallo dei chip, B nel chip da 4 MiB) e la regione RO in cima al chip da
# 4 MiB. In dist/ anche le immagini dei due chip, per un programmatore
# esterno. Dall'interno si scrive con flashrom (docs/flashing.md), o, dalla
# v1.3.0, con la capsula, che scrive uno slot (docs/update.md). Sul M920x
# 24 MiB (16 + 8), con la mappa di boards/m920x/flash.fmd (docs/m920x.md).
#
# I file in dist/: <board>-coreboot-<versione>-<variante>.rom, e il nome
# della release: vX.Y.Z-<variante> sul W541, vX.Y.Z-<board>-<variante> per
# le altre (boards/<board>/board.sh, BOARD_FLAVOUR_PREFIX).
#
# La capsula (w541-coreboot-<versione>-<variante>.cap): la ROM con il
# manifest RMAP delle regioni che il firmware riscrive (BOARD_CAPSULE_REGIONS
# della board, o CAPSULE_REGIONS: i due slot, di cui il payload scrive solo
# quello che non gira, e sul W541 il training della RAM),
# firmata con GenerateCapsule di EDK2. La chiave privata arriva solo
# dall'ambiente, CAPSULE_SIGNING_KEY (PEM; nella CI il secret omonimo), e
# deve essere quella del certificato keys/capsule-signing.pem, di cui le ROM
# si fidano. Accanto, il pacchetto per fwupd (.cab, tools/fwupd-cab.py), con
# la capsula firmata anche per fwupd da jcat-tool, e i metadati del remote
# fwupd (ourobios.xml.gz e la sua firma .jcat, configs/fwupd/ourobios.conf):
# i .cab delle due varianti con gli indirizzi delle release. La versione
# nell'ESRT e nella capsula e' X.Y.Z.R, un byte ciascuno (il "quad" di
# fwupd): X.Y.Z.0 per --version vX.Y.Z, la release prima con R = N per
# vX.Y.Z-rcN (fw_version). Con le altre versioni (dev, ci-...) la capsula non
# si fa e CONFIG_DRIVERS_EFI_MAIN_FW_VERSION e' 0: coreboot allora mette
# nell'ESRT X << 16 | Y di un "X.Y" nella versione (v1.4-prova: 0x00010004),
# 0 se non c'e' (dev-<commit>). La revisione del firmware nella tabella di
# sistema UEFI (PcdFirmwareRevision di EDK2, fw_revision) e' invece X.Y.Z.N
# della release a cui porta, N = 0 per vX.Y.Z (v1.3.10-rc15: 0x01030a0f),
# 0 con le altre versioni.
set -euo pipefail
O="$(cd "$(dirname "$0")/.." && pwd)"

# coreboot: il commit pinnato e il suo git describe (l'albero di lavoro e' un
# clone di quel commit solo, senza tag: la versione nelle ROM la diamo noi)
COREBOOT_REPO="https://github.com/coreboot/coreboot.git"
COREBOOT_COMMIT="7d7fb16cb0514d7383e6e6125ca05911298ab5c9"
COREBOOT_DESCRIBE="26.12-3-g7d7fb16cb051"

# I submodule che servono a questa board, "nome percorso URL": gli URL di
# .gitmodules sono review.coreboot.org, qui i mirror su GitHub. Gli altri non
# si scaricano e make gira con UPDATED_SUBMODULES=1 (niente fetch da solo).
SUBMODULES=(
	"vboot 3rdparty/vboot https://github.com/coreboot/vboot.git"
	"libhwbase 3rdparty/libhwbase https://github.com/coreboot/libhwbase.git"
	"libgfxinit 3rdparty/libgfxinit https://github.com/coreboot/libgfxinit.git"
	"intel-microcode 3rdparty/intel-microcode https://github.com/coreboot/intel-microcode.git"
	# FSP-M e FSP-S di Coffee Lake (CoffeeLakeFspBinPkg), per il M920x
	"3rdparty/fsp 3rdparty/fsp https://github.com/coreboot/fsp.git"
	# cmocka 2.0.5 per le prove unitarie di coreboot (coreboot-unit-test): da
	# 26.12 tests/ lo vuole, e con un cmocka del sistema piu' vecchio (1.1.7 su
	# Ubuntu 24.04) compila quello del submodule
	"3rdparty/cmocka 3rdparty/cmocka https://github.com/coreboot/cmocka.git"
)

# EDK2 di MrChromebox (CONFIG_EDK2_REPO_MRCHROMEBOX) nella cartella dove lo
# cerca il Makefile del payload: il payload delle ROM fino alla v1.5.0, e da
# li' l'origine del package su TianoCore (tools/edk2-import.py, sotto),
# EDK2_MRCHROMEBOX_COMMIT con patches/edk2. Le patch vanno nell'albero come
# modifiche, non come commit: il Makefile riporta al commit pinnato un
# albero pulito, ma uno con modifiche lo lascia com'e' ("Working directory
# not clean; will not overwrite"). I defconfig su questo EDK2 hanno solo
# CONFIG_EDK2_TAG_OR_REV, il suo commit; quelli sul package
# EDK2_PACKAGE_CONFIG (edk2_base)
EDK2_REPO="https://github.com/mrchromebox/edk2"
EDK2_MRCHROMEBOX_COMMIT="d3c63762f4c905cb546ce5160db8f33c7650302d"
# Le copie del progetto dei repository che MrChromebox riscrive (EDK2 e il
# submodule LvglPkg): un fork con un tag pin-<12 cifre> per ogni commit che
# una release ha pinnato. Un commit tolto dal suo ramo non arriva piu' con
# un clone, e GitHub lo da' per hash solo finche' lo tiene: prepare lo prende
# dal tag del fork (pinned_commit); tools/upstream.sh mirror controlla ogni
# settimana che i tag ci siano
EDK2_MIRROR="https://github.com/debianita22/edk2"
LVGLPKG_MIRROR="https://github.com/debianita22/LvglPkg"
EDK2_SUBDIR="payloads/external/edk2/workspace/mrchromebox"
# I submodule di EDK2 che la build usa: OpenSSL (senza i suoi, prove e
# provider, 1.5 GiB), brotli di BaseTools (BrotliCompress si compila con gli
# altri strumenti) e LvglPkg con la sua LVGL. Gli altri (mbedtls, libspdm,
# mipisyst, jansson, oniguruma, libfdt, cmocka, googletest, il TPM...)
# restano fuori: submodule.active nel .git/config di EDK2 li toglie anche al
# "git submodule update --init --recursive" del Makefile di coreboot, che
# li clonerebbe tutti (2.8 GiB, tre volte il tempo di prepare)
EDK2_SUBMODULES=(CryptoPkg/Library/OpensslLib/openssl BaseTools/Source/C/BrotliCompress/brotli LvglPkg)
# EDK II di TianoCore, per tools/build.sh edk2-upstream (la prima fase del
# passaggio a TianoCore, docs/roadmap.md): un tag stabile al suo commit, accanto
# all'EDK2 di MrChromebox nel workspace del Makefile del payload (la cartella
# e' il proprietario del repository). I submodule come sopra, senza LvglPkg e
# con libfdt, che MdePkg/Library/BaseFdtLib compila per UefiPayloadPkg
EDK2_UPSTREAM_REPO="https://github.com/tianocore/edk2"
EDK2_UPSTREAM_TAG="edk2-stable202611"
EDK2_UPSTREAM_COMMIT="556dcfb466e9f05affeaff881d738807f8156d3c"
EDK2_UPSTREAM_SUBDIR="payloads/external/edk2/workspace/tianocore"
EDK2_UPSTREAM_SUBMODULES=(CryptoPkg/Library/OpensslLib/openssl BaseTools/Source/C/BrotliCompress/brotli
	MdePkg/Library/BaseFdtLib/libfdt)
# Il package del progetto su EDK II di TianoCore (docs/edk2-migration.md,
# fasi (b) e (c)): edk2/OuroBiosPkg, con patches/tianocore sull'albero del
# tag (tools/edk2-import.py fa l'uno e l'altra dall'EDK2 di MrChromebox con
# patches/edk2), e LvglPkg, nella cartella dell'albero che nomina
# CONFIG_EDK2_PACKAGES_PATH, relativa alla cima dell'albero (patch 0216)
EDK2_PACKAGES_SUBDIR="payloads/external/edk2/workspace/packages"
# LvglPkg di MrChromebox, il setup grafico: un package a se' accanto a
# OuroBiosPkg, al commit del submodule dell'EDK2 di MrChromebox dei
# defconfig (tools/edk2-import.py --check lo controlla), con patches/lvglpkg
LVGLPKG_REPO="https://github.com/MrChromebox/LvglPkg.git"
LVGLPKG_COMMIT="04364528788e1d36a1bb1b008564f6bef764f3fc"
# LVGL, il submodule di LvglPkg, che lo tiene a v9.6.0: il progetto lo porta
# in testa al ramo LVGL_BRANCH della v9.6, l'ultima della serie 9 (il tag
# v9.6.1 e i fix arrivati dopo). patches/lvglpkg e' per questo commit (0019-0020, 0022),
# in tutti e due gli EDK2 (lvgl_pin); tools/upstream.sh lvgl dice i commit
# nuovi del ramo e le release dopo
LVGL_REPO="https://github.com/lvgl/lvgl.git"
LVGL_BRANCH="release/v9.6"
LVGL_COMMIT="a750e259ae0b118083f711d581cda240a0216365"
LVGL_DESCRIBE="v9.6.1-2-ga750e259ae0b"
# Le righe di un defconfig per il payload dal package: un repository
# "custom", a cui il Makefile di coreboot passa le opzioni dei fork come a
# quello di MrChromebox (patch 0217), il tag stabile e la piattaforma del
# package (patch 0216); Secure Boot, che senza il repository di MrChromebox
# non e' di default
EDK2_PACKAGE_CONFIG=(
	"CONFIG_EDK2_REPO_CUSTOM=y"
	"CONFIG_EDK2_REPOSITORY=\"${EDK2_UPSTREAM_REPO}\""
	"CONFIG_EDK2_TAG_OR_REV=\"${EDK2_UPSTREAM_COMMIT}\""
	"CONFIG_EDK2_PLATFORM_DSC=\"OuroBiosPkg/OuroBiosPkg.dsc\""
	"CONFIG_EDK2_PACKAGES_PATH=\"${EDK2_PACKAGES_SUBDIR}\""
	"CONFIG_EDK2_SECURE_BOOT_SUPPORT=y"
)
# Il timer delle due ROM di EDK2_UPSTREAM_TAG senza patch: quello del local
# APIC di UefiPayloadPkg (TIMER_SUPPORT=LAPIC; il Makefile di coreboot passa
# CONFIG_EDK2_USE_LAPIC_TIMER solo ai fork), che abbassa il TPL con
# NestedInterruptTplLib, al clock del local APIC di QEMU (1 GHz, come in
# OvmfPkg: sotto TCG CPUID non dice quello dell'hypervisor). L'HPET, il
# timer delle board, non lo fa fino alla patch edk2/0069: sotto TCG i suoi
# interrupt si annidano senza limite, e da edk2-stable202611 il payload DEBUG
# si ferma all'ASSERT del DXE core (mInterruptEnableNestDepth < (3 + 16) in
# Tpl.c, ef437b30ad), in un passo diverso ogni volta (docs/edk2-migration.md,
# edk2-stable202611)
EDK2_UPSTREAM_TIMER="-D TIMER_SUPPORT=LAPIC --pcd gEfiMdePkgTokenSpaceGuid.PcdFSBClock=1000000000"
# I passi di qemu-smoke.py --upstream che EDK2_UPSTREAM_TAG non passa per una
# lacuna nota (docs/edk2-migration.md, "Step (a)"), "passo:testo" con il
# testo del suo messaggio: non fermano edk2-upstream; uno di loro che passa,
# o che non passa per altro, la ferma, e va rivisto qui e nella pagina.
#   servizi runtime: SmmStoreLib passa a SMM gli argomenti in dati dei
#     servizi runtime, che boot.efi sposta, e SetVariable() da'
#     EFI_DEVICE_ERROR (la patch 0134 e edk2/0029, 0044)
#   TPM 1.2: UefiPayloadPkg non ha i driver TCG (c111515 di MrChromebox)
#   variabili autenticate: SmmStoreFvbRuntimeDxe formatta lo store con
#     gEfiVariableGuid (la riga di SmmStoreFvbRuntimeDxe.c di 2686758)
EDK2_UPSTREAM_GAPS=(
	"servizi runtime:SetVariable OuroRelocA: FAIL 0x8000000000000007"
	"TPM 1.2:no EFI_TCG2_PROTOCOL or EFI_TCG_PROTOCOL"
	"variabili autenticate:store normale (gEfiVariableGuid)"
)
# Le lacune della ROM del package (edk2/OuroBiosPkg con patches/tianocore),
# "passo:testo" come sopra: quelle di EDK2_UPSTREAM_TAG che il package e le
# patch portate non chiudono ancora. Nessuna: il package ha i moduli e la
# piattaforma del payload delle ROM
EDK2_PACKAGE_GAPS=()
# I font della schermata di aggiornamento del firmware (patches/edk2/0026):
# tools/ui-font.py li fa da quelli di LVGL nell'albero di EDK2, dopo le patch
UI_FONT_LVGL="LvglPkg/Library/LvglLib/lvgl/src/font"
UI_FONT_OUT="UefiPayloadPkg/Library/UpdateScreenLib/UpdateScreenFont.c"

# iPXE (patch 0075, CONFIG_EDK2_ENABLE_IPXE): il Makefile di coreboot lo
# clona da git.ipxe.org al commit di IPXE_STABLE (STABLE_COMMIT_ID) e lo
# compila; prepare lo clona prima dal mirror GitHub, con i tag (git describe
# ne fa la versione), allo stesso commit, che deve essere IPXE_COMMIT: un
# nuovo pin di coreboot che lo cambia si ferma li', e IPXE_COMMIT va nelle
# note delle release (tools/ci.sh) e nel file del layout. CSMWrap (patch 0076,
# CONFIG_EDK2_ENABLE_CSMWRAP): un BIOS legacy come voce di boot, compilato
# da prepare al commit pinnato con i suoi submodule e messo nella cartella
# di ogni board dell'albero; la versione che scrive nel binario e' il
# commit, non la data, e SeaBIOS non ci mette ora e host perche' l'albero
# e' pulito.
IPXE_REPO="https://github.com/ipxe/ipxe.git"
IPXE_COMMIT="21f9cda4d5fdaa3ccb211bdc1e19ecad391fd6af"
IPXE_SUBDIR="payloads/external/iPXE/ipxe"
CSMWRAP_REPO="https://github.com/CSMWrap/CSMWrap.git"
CSMWRAP_COMMIT="008f141f419db566f6f4ee23bfe394f6a4e638d7"
# csmwrap.efi nella cartella di ogni board dell'albero (<board>/csmwrap.efi)
CSMWRAP_NAME=csmwrap.efi

# I file comuni a tutte le board che vanno nella cartella della board
# nell'albero (<board>/<nome>), accanto a quelli di BOARD_TREE_FILES di
# boards/<board>/board.sh: i defconfig li cercano li'. Il boot splash no:
# nomina la macchina, e ogni board ha il suo in BOARD_TREE_FILES.
COMMON_TREE_FILES=(keys/capsule-signing.pem)
# Le regioni che una capsula riscrive, il default delle board senza
# BOARD_CAPSULE_REGIONS (W541) e di update-test: il training della RAM, che
# il codice nuovo rifa' al primo avvio, e lo slot RW di vboot che non gira
# (la capsula li porta tutti e due, il payload sceglie: edk2 0015). Le altre
# restano: la regione RO, variabili UEFI (SMMSTORE), VPD, registro degli
# eventi, dati di vboot (li aggiorna il payload), IFD, GbE, ME. Sul M920x il
# training resta (BOARD_CAPSULE_REGIONS: quando la sua versione basta, e
# quando no, in boards/m920x/board.sh). tools/update.py ha le stesse liste
# (REGIONS, CURRENT_REGIONS: ci-check.sh)
CAPSULE_REGIONS=(RW_MRC_CACHE RW_SECTION_A RW_SECTION_B)
CAPSULE_CERT=keys/capsule-signing.pem
# i metadati del remote fwupd, nella release mrc (configs/fwupd/ourobios.conf)
FWUPD_METADATA=ourobios.xml.gz
# La prova dell'aggiornamento (update-test): il GUID dell'FMP delle ROM di
# prova, che non e' quello di una variante; le ROM A, B, C e D con le loro
# versioni e la minima; quella con lo schermo, per il setup del payload (la
# grafica rallenta gli avvii, le altre non ce l'hanno); la patch per q35, che
# va solo nel worktree della prova
UPDATE_TEST_GUID="b195f75a-8f95-4282-950c-ee9dd1099ec9"
# Le versioni nel formato delle release (fw_version): A v1.0.1, B v1.0.2-rc1,
# C v1.0.2, D v1.1.0, la minima v1.0.1. B, la release a cui si torna dal
# setup e con update.py rollback, e' una rc il cui X.Y.Z letto nel formato
# di prima (X << 24 | Y << 16 | Z, 0x01000002) sta sotto la minima: un
# parser dei nomi delle release rimasto a quel formato (coreboot, patch
# 0065; il setup, edk2/0020) rifiuterebbe di tornarci
UPDATE_TEST_ROMS=("A 0x01000100" "B 0x01000101" "C 0x01000200" "D 0x01010000")
UPDATE_TEST_LSV=0x01000100
UPDATE_TEST_SCREEN=D
UPDATE_TEST_PATCH=patches/test/q35-update-test.patch
# Le chiavi pubbliche di vboot (tools/vboot-keys.sh), le stesse per tutte le
# board, in <board>/vboot/ dell'albero. La chiave privata della chiave dati
# (firmware_data_key.vbprivk) arriva solo da VBOOT_SIGNING_KEY (base64) e sta
# nell'albero solo durante le build: senza, i defconfig puntano alle chiavi
# di prova di vboot.
VBOOT_KEYS=(keys/vboot/root_key.vbpubk keys/vboot/recovery_key.vbpubk
	keys/vboot/kernel_subkey.vbpubk keys/vboot/firmware.keyblock
	keys/vboot/firmware_data_key.vbpubk)
VBOOT_PRIVKEY_NAME=vboot/firmware_data_key.vbprivk
# La chiave Optimus (patch 0036, CONFIG_LENOVO_HASWELL_NVIDIA_OPVK): il DSDT
# la include da questo file, che la patch fa ignorare a git
OPVK_FILE=blobs/opvk.inc
OPVK_TREE=src/mainboard/lenovo/haswell/acpi/opvk.inc

# git am: il committer e le date fisse rendono uguale ogni volta il commit in
# cima all'albero (genbuild_h.sh ne prende data e hash)
export GIT_COMMITTER_NAME="ourobios"
export GIT_COMMITTER_EMAIL="ourobios@users.noreply.github.com"

say()  { printf '\n\033[1m==> %s\033[0m\n' "$*"; }
die()  { note error "$*"; printf '\033[31m[x] %s\033[0m\n' "$*" >&2; exit 1; }
# un'annotazione del job, se gira nella CI (si legge anche dall'API)
note() {
	[ -n "${GITHUB_ACTIONS:-}" ] || return 0
	local title="build.sh" msg="$2"
	if [ $# -ge 3 ]; then title="$2"; msg="$3"; fi
	msg="${msg//'%'/'%25'}"; msg="${msg//$'\r'/}"; msg="${msg//$'\n'/'%0A'}"
	title="${title//'%'/'%25'}"; title="${title//:/'%3A'}"; title="${title//,/'%2C'}"
	echo "::$1 title=${title}::${msg}"
}
# Dopo un errore: le ultime righe dei log $2... in un'annotazione ($1 il
# titolo). Il log intero di un job non sempre si scarica, le annotazioni si'.
failure_report() {
	local title="$1" f msg=""
	shift
	for f in "$@"; do
		[ -s "${f}" ] || continue
		msg+="== ${f#"${WORK}/"}"$'\n'"$(tail -n 40 "${f}" | sed 's/\x1b\[[0-9;]*m//g' | cut -c1-300)"$'\n'
	done
	[ -n "${msg}" ] && note error "${title}"$'\n'"${msg}"
	return 0
}

BOARDS=()
VARIANTS=()
VERSION=""
TOOLCHAIN=crossgcc
WITH=()
RELEASE=no
WORK="${O}/work"
DIST="${O}/dist"
JOBS="$(nproc 2>/dev/null || echo 2)"
CMDS=()
while [ $# -gt 0 ]; do
	case "$1" in
		--board)     BOARDS+=("${2:?--board w541|m920x|all}"); shift 2 ;;
		--variant)   VARIANTS+=("${2:?--variant mrc|nri|fsp}"); shift 2 ;;
		--version)   VERSION="${2:?--version V}"; shift 2 ;;
		--toolchain) TOOLCHAIN="${2:?--toolchain crossgcc|host}"; shift 2 ;;
		--with)      WITH+=("${2:?--with NOME}"); shift 2 ;;
		--release)   RELEASE=yes; shift ;;
		--work)      WORK="$(realpath -m "${2:?--work DIR}")"; shift 2 ;;
		--dist)      DIST="$(realpath -m "${2:?--dist DIR}")"; shift 2 ;;
		--jobs)      JOBS="${2:?--jobs N}"; shift 2 ;;
		-h|--help)   sed -n '2,/^set -euo/p' "$0" | sed '$d; s/^# \{0,1\}//'; exit 0 ;;
		prepare|toolchain|config|roms|repro|menu|smoke|update-test|edk2-unit-test|coreboot-unit-test|edk2-upstream|edk2-parity|keys|toolchain-key) CMDS+=("$1"); shift ;;
		*) die "argomento sconosciuto: $1 (tools/build.sh --help)" ;;
	esac
done
[ ${#CMDS[@]} -gt 0 ] || CMDS=(prepare toolchain roms)
case "${TOOLCHAIN}" in crossgcc|host) ;; *) die "toolchain '${TOOLCHAIN}': crossgcc o host" ;; esac
case "${JOBS}" in ''|*[!0-9]*|0) die "--jobs ${JOBS}: un numero" ;; esac
if [ -z "${VERSION}" ]; then
	VERSION="dev-$(git -C "${O}" rev-parse --short=7 HEAD 2>/dev/null || echo local)"
fi
case "${VERSION}" in
	''|*[!A-Za-z0-9._-]*) die "versione '${VERSION}': solo lettere, cifre e . _ -" ;;
	*-mrc|*-nri|*-fsp) die "versione '${VERSION}': senza la variante, la aggiunge lo script" ;;
esac
for w in "${WITH[@]}"; do
	case "${w}" in ''|*[!A-Za-z0-9._-]*) die "--with '${w}': il nome di un file di patches/optional/ senza .patch" ;; esac
	[ -f "${O}/patches/optional/${w}.patch" ] || die "--with ${w}: patches/optional/${w}.patch non c'e'"
done
if [ "${RELEASE}" = yes ]; then
	[ "${TOOLCHAIN}" = crossgcc ] || die "--release: solo con il crossgcc di coreboot"
	[ ${#WITH[@]} -eq 0 ] || die "--release: niente patch opzionali (--with)"
fi

TREE="${WORK}/coreboot"
XGCC="${TREE}/util/crossgcc/xgcc"
STAMP="${WORK}/prepared"
EDK2_DIR="${TREE}/${EDK2_SUBDIR}"

# Le board: boards/<board>/board.sh, una per cartella
all_boards() {
	local f
	for f in "${O}"/boards/*/board.sh; do
		[ -f "${f}" ] || continue
		f="${f%/board.sh}"
		printf '%s\n' "${f##*/}"
	done | LC_ALL=C sort
}
# La board $1: le variabili BOARD_* del suo board.sh
BOARD=""
load_board() {
	local f="${O}/boards/$1/board.sh"
	[ -f "${f}" ] || die "board '$1': manca boards/$1/board.sh"
	unset BOARD_NAME BOARD_VARIANTS BOARD_FLAVOUR_PREFIX BOARD_SINCE BOARD_TREE BOARD_TREE_FILES \
		BOARD_SUMS BOARD_ROM_SIZE BOARD_CHIPS BOARD_BOOT_CHIP BOARD_INTEL_SIZE \
		BOARD_REFERENCE BOARD_RO_INTERFACE BOARD_RO_SINCE BOARD_CPUIDS BOARD_SMOKE_SIZES \
		BOARD_SLOT_FILES BOARD_GBE BOARD_VBIOS BOARD_OPVK BOARD_CONFIG_WANT BOARD_CAPSULE_REGIONS BOARD_FSPM_SETTINGS
	unset -f board_defconfig
	# shellcheck source=/dev/null
	. "${f}"
	BOARD="$1"
	: "${BOARD_FLAVOUR_PREFIX:=}"
	if [ -z "${BOARD_SMOKE_SIZES+x}" ]; then BOARD_SMOKE_SIZES=(1920x1080); fi
	if [ -z "${BOARD_CAPSULE_REGIONS+x}" ]; then BOARD_CAPSULE_REGIONS=("${CAPSULE_REGIONS[@]}"); fi
}
# La board $1, e VARIANTS: le varianti da costruire (quelle di --variant
# che la board ha, o tutte)
use_board() {
	local v w found
	load_board "$1"
	VARIANTS=()
	for v in "${BOARD_VARIANTS[@]}"; do
		if [ ${#REQ_VARIANTS[@]} -eq 0 ]; then
			VARIANTS+=("${v}")
			continue
		fi
		for w in "${REQ_VARIANTS[@]}"; do
			if [ "${w}" = "${v}" ]; then VARIANTS+=("${v}"); fi
		done
	done
	if [ ${#VARIANTS[@]} -eq 0 ]; then
		found="$(printf '%s ' "${BOARD_VARIANTS[@]}")"
		die "board ${BOARD}: nessuna delle varianti chieste (${REQ_VARIANTS[*]}); ha: ${found% }"
	fi
}
# Le board di --board: all per tutte, w541 senza --board
REQ_VARIANTS=("${VARIANTS[@]}")
# La board $1 e' nelle release di VERSION? BOARD_SINCE di board.sh: la prima
# versione con la board, sue rc comprese (tools/ci.sh fa lo stesso conto);
# le versioni che non sono di release (dev-..., ci-...) hanno ogni board
board_in_version() {
	local since
	since="$(load_board "$1"; printf '%s' "${BOARD_SINCE:-}")"
	[ -n "${since}" ] || return 0
	[[ "${VERSION}" =~ ^v[0-9]+\.[0-9]+\.[0-9]+(-rc[0-9]+)?$ ]] || return 0
	[ "$(printf '%s\n' "${since}" "${VERSION%%-*}" | sort -V | sed -n 1p)" = "${since}" ]
}
if [ ${#BOARDS[@]} -eq 0 ]; then
	BOARDS=(w541)
elif [ "${BOARDS[*]}" = all ]; then
	BOARDS=()
	for b in $(all_boards); do
		if board_in_version "${b}"; then
			BOARDS+=("${b}")
		else
			echo "  --  board ${b}: non nelle release di ${VERSION} (BOARD_SINCE in boards/${b}/board.sh)" >&2
		fi
	done
fi
for b in "${BOARDS[@]}"; do
	[ -f "${O}/boards/${b}/board.sh" ] || die "board '${b}': non c'e' boards/${b}/board.sh ($(all_boards | paste -sd ' '))"
	if [ "${RELEASE}" = yes ] && ! board_in_version "${b}"; then
		die "--release ${VERSION}: la board ${b} non e' nelle release di questa versione (BOARD_SINCE in boards/${b}/board.sh)"
	fi
done
# ogni --variant deve essere di qualche board scelta
for w in "${REQ_VARIANTS[@]}"; do
	found=no
	for b in "${BOARDS[@]}"; do
		load_board "${b}"
		for v in "${BOARD_VARIANTS[@]}"; do
			if [ "${v}" = "${w}" ]; then found=yes; fi
		done
	done
	[ "${found}" = yes ] || die "variante '${w}': non e' di ${BOARDS[*]}"
done
use_board "${BOARDS[0]}"

# La chiave di una variante $1 della board: la sua cartella di build
# nell'albero (build-<chiave>) e il suo nome nelle release, senza le patch
# opzionali: mrc, nri sul W541; m920x-fsp
bkey() { printf '%s%s' "${BOARD_FLAVOUR_PREFIX}" "$1"; }
# Il defconfig della variante $1 della board
defconfig() { printf '%s/%s' "${O}" "$(board_defconfig "$1")"; }

# I file che prepare mette nelle cartelle delle board nell'albero, per tutte
# le board: "sorgente destinazione", uno per riga (la destinazione relativa
# all'albero: <cartella della board>/<nome>)
tree_files() {
	local b p src name
	for b in $(all_boards); do
		(
			load_board "${b}"
			for p in "${BOARD_TREE_FILES[@]}" "${COMMON_TREE_FILES[@]}"; do
				src="${p%%:*}"
				name="${p#*:}"
				[ "${name}" != "${p}" ] || name="$(basename "${src}")"
				printf '%s %s/%s\n' "${src}" "${BOARD_TREE}" "${name}"
			done
			for p in "${VBOOT_KEYS[@]}"; do
				printf '%s %s/vboot/%s\n' "${p}" "${BOARD_TREE}" "$(basename "${p}")"
			done
		)
	done
}
# Le cartelle delle board nell'albero, e i file SHA256SUMS dei loro blob
board_trees() { local b; for b in $(all_boards); do (load_board "${b}"; echo "${BOARD_TREE}"); done; }
board_sums()  { local b; for b in $(all_boards); do (load_board "${b}"; printf '%s\n' "${BOARD_SUMS[@]}"); done; }

# Le patch di patches/series (o di patches/$1/series), una per riga (vuote e
# # saltate)
series() { sed -e 's/#.*//' -e 's/[[:space:]]*$//' "${O}/patches/${1:+$1/}series" | sed '/^$/d'; }

# Il commit di EDK2, lo stesso in tutti i defconfig di tutte le board
# (ci-check.sh lo controlla): quello del primo defconfig della board scelta
edk2_rev() { sed -n 's/^CONFIG_EDK2_TAG_OR_REV="\([0-9a-f]\{40\}\)"$/\1/p' "$(defconfig "${BOARD_VARIANTS[0]}")"; }
# Su quale EDK2 sono i defconfig: package (EDK2_PACKAGE_CONFIG, TianoCore al
# tag con patches/tianocore, edk2/OuroBiosPkg e LvglPkg) o mrchromebox (il
# commit di MrChromebox con patches/edk2 e patches/lvglpkg)
edk2_base() {
	if grep -qx 'CONFIG_EDK2_PLATFORM_DSC="OuroBiosPkg/OuroBiosPkg.dsc"' "$(defconfig "${BOARD_VARIANTS[0]}")"; then
		echo package
	else
		echo mrchromebox
	fi
}
# L'albero di EDK2 delle ROM: TianoCore per il package, se no quello di
# MrChromebox (EDK2_DIR sopra): GenerateCapsule e AppendRmapManifest.py
# delle capsule vengono da li'
if [ "$(edk2_base)" = package ]; then EDK2_DIR="${TREE}/${EDK2_UPSTREAM_SUBDIR}"; fi

# L'impronta di cio' che prepare mette nell'albero: commit, patch, blob. Le
# altre fasi la confrontano con quella scritta da prepare.
state() {
	(
		cd "${O}" || exit 1
		echo "${COREBOOT_COMMIT}"
		printf '%s\n' "${SUBMODULES[@]}"
		local p
		while read -r p; do sha256sum "patches/${p}"; done < <(series)
		for p in "${WITH[@]}"; do sha256sum "patches/optional/${p}.patch"; done
		edk2_rev
		if [ "$(edk2_base)" = package ]; then
			echo "${EDK2_UPSTREAM_COMMIT}"
			printf '%s\n' "${EDK2_UPSTREAM_SUBMODULES[@]}"
			while read -r p; do sha256sum "patches/tianocore/${p}"; done < <(series tianocore)
			find edk2/OuroBiosPkg -type f -print0 | LC_ALL=C sort -z | xargs -0 sha256sum
			echo "${LVGLPKG_COMMIT}"
		else
			printf '%s\n' "${EDK2_SUBMODULES[@]}"
			while read -r p; do sha256sum "patches/edk2/${p}"; done < <(series edk2)
		fi
		while read -r p; do sha256sum "patches/lvglpkg/${p}"; done < <(series lvglpkg)
		echo "${LVGL_COMMIT}"
		sha256sum tools/ui-font.py
		local src dst
		while read -r src dst; do echo "${dst}"; sha256sum "${src}"; done < <(tree_files)
		sha256sum "${OPVK_FILE}"
		echo "${IPXE_COMMIT}"
		echo "${CSMWRAP_COMMIT}"
	) | sha256sum | cut -d' ' -f1
}
need_prepared() {
	[ -f "${STAMP}" ] && [ "$(cat "${STAMP}")" = "$(state)" ] \
		|| die "l'albero in ${TREE} non e' pronto o e' di altre patch: prima tools/build.sh prepare (con le stesse --with)"
}

# make nell'albero, con la cartella di build della variante $1
mk() {
	mk_in "${TREE}" "$@"
}
# make nell'albero $1 (o nel worktree di update-test), cartella di build $2
mk_in() {
	local t="$1" v="$2"; shift 2
	make -C "${t}" obj="build-${v}" DOTCONFIG="build-${v}/.config" \
		UPDATED_SUBMODULES=1 KERNELVERSION="${COREBOOT_DESCRIBE}" "$@"
}
# Ogni riga del defconfig della cartella di build $1 nel suo .config: un
# simbolo con le dipendenze non soddisfatte sparisce senza errori
defconfig_kept() {
	local line miss=0
	while IFS= read -r line; do
		grep -qxF -- "${line}" "$1/.config" || { echo "  NO  ${line}"; miss=1; }
	done < "$1/defconfig"
	return "${miss}"
}

# Le patch opzionali nei nomi: +NOME
withs() {
	local w
	for w in "${WITH[@]}"; do printf '+%s' "${w}"; done
}
# Il nome della variante $1 nelle release, con le patch opzionali: mrc,
# mrc+NOME sul W541; m920x-fsp
flavour() { printf '%s%s' "$(bkey "$1")" "$(withs)"; }
# CONFIG_LOCALVERSION della variante $1, e il nome dei suoi file in dist/:
# <board>-coreboot-<versione>-<variante>
localversion() { printf 'ouroBIOS-%s-%s' "${VERSION}" "$(flavour "$1")"; }
romname()      { printf '%s-coreboot-%s-%s%s' "${BOARD}" "${VERSION}" "$1" "$(withs)"; }

# La versione per l'ESRT e la capsula, X.Y.Z.R un byte ciascuno (il "quad"
# di fwupd): vX.Y.Z -> X.Y.Z.0; vX.Y.Z-rcN -> la release prima con R = N
# (v1.3.7-rc2 -> 1.3.6.2), cosi' le rc vengono dopo la release precedente e
# prima di quella a cui portano. 0x00000000 per le altre versioni (dev,
# ci-...): niente capsula. fw_quad: la stessa come X.Y.Z.R (fwupd)
fw_quad() {
	local v
	v=$(( $(fw_version) ))
	printf '%d.%d.%d.%d' $(( v >> 24 )) $(( (v >> 16) & 255 )) $(( (v >> 8) & 255 )) $(( v & 255 ))
}
fw_version() {
	local x y z r v
	if [[ "${VERSION}" =~ ^v(0|[1-9][0-9]{0,2})\.(0|[1-9][0-9]{0,2})\.(0|[1-9][0-9]{0,2})(-rc([1-9][0-9]{0,2}))?$ ]]; then
		x=$((10#${BASH_REMATCH[1]})); y=$((10#${BASH_REMATCH[2]})); z=$((10#${BASH_REMATCH[3]}))
		r=$((10#${BASH_REMATCH[5]:-0}))
		if [ "${x}" -le 255 ] && [ "${y}" -le 255 ] && [ "${z}" -le 255 ] && [ "${r}" -le 255 ]; then
			v=$(( (x << 24) | (y << 16) | (z << 8) ))
			if [ "${r}" -eq 0 ]; then
				printf '0x%08x' "${v}"
				return
			elif [ "${v}" -ge 256 ]; then
				printf '0x%08x' $(( v - 256 + r ))
				return
			fi
		fi
	fi
	printf '0x%08x' 0
}

# La revisione del firmware nella tabella di sistema UEFI (FirmwareRevision,
# PcdFirmwareRevision di EDK2): X << 24 | Y << 16 | Z << 8 | N per
# vX.Y.Z-rcN, N = 0 per vX.Y.Z (v1.3.10-rc14 -> 0x01030a0e, v1.3.10 ->
# 0x01030a00); 0 per le altre versioni. Non e' la versione dell'ESRT
# (fw_version), in cui una rc conta come la release prima: questa dice quale
# release gira anche sotto macOS, dove OpenCore sostituisce lo SMBIOS
# (firmware-revision in IODeviceTree:/efi, docs/update.md)
fw_revision() {
	local x y z r
	if [[ "${VERSION}" =~ ^v(0|[1-9][0-9]{0,2})\.(0|[1-9][0-9]{0,2})\.(0|[1-9][0-9]{0,2})(-rc([1-9][0-9]{0,2}))?$ ]]; then
		x=$((10#${BASH_REMATCH[1]})); y=$((10#${BASH_REMATCH[2]})); z=$((10#${BASH_REMATCH[3]}))
		r=$((10#${BASH_REMATCH[5]:-0}))
		if [ "${x}" -le 255 ] && [ "${y}" -le 255 ] && [ "${z}" -le 255 ] && [ "${r}" -le 255 ]; then
			printf '0x%08x' $(( (x << 24) | (y << 16) | (z << 8) | r ))
			return
		fi
	fi
	printf '0x%08x' 0
}

# CONFIG_EDK2_CUSTOM_BUILD_PARAMS della variante $1: le opzioni di EDK2 del
# suo defconfig e la revisione del firmware (fw_revision)
edk2_params() {
	local p
	p="$(sed -n 's/^CONFIG_EDK2_CUSTOM_BUILD_PARAMS="\(.*\)"$/\1/p' "$(defconfig "$1")")"
	# il log del TPM 2.0 di Tcg2Dxe: 256 KiB, non 64 (il default), che sul
	# M920x le variabili di Secure Boot (dbx da sola 21 KiB), le misure di
	# coreboot e i comandi di GRUB riempivano prima di ExitBootServices: gli
	# eventi dopo estendevano i PCR senza entrare nel log (PCR 5)
	printf 'CONFIG_EDK2_CUSTOM_BUILD_PARAMS="%s--pcd gEfiSecurityPkgTokenSpaceGuid.PcdTcgLogAreaMinLen=0x40000 --pcd gEfiMdeModulePkgTokenSpaceGuid.PcdFirmwareRevision=%s"\n' \
		"${p:+${p} }" "$(fw_revision)"
}

# Il tag di un numero dell'ESRT (l'inverso di fw_version, come version_str di
# tools/update.py): 0x01030600 -> v1.3.6, 0x01030602 -> v1.3.7-rc2
fw_tag() {
	local v=$(( $1 )) r
	if [ $(( v & 255 )) -eq 0 ]; then
		printf 'v%d.%d.%d' $(( v >> 24 )) $(( (v >> 16) & 255 )) $(( (v >> 8) & 255 ))
	else
		r=$(( (v & ~255) + 256 ))
		printf 'v%d.%d.%d-rc%d' $(( r >> 24 )) $(( (r >> 16) & 255 )) $(( (r >> 8) & 255 )) $(( v & 255 ))
	fi
}

cmd_prepare() {
	say "coreboot ${COREBOOT_DESCRIBE} (${COREBOOT_COMMIT:0:12})"
	rm -f "${STAMP}"
	mkdir -p "${WORK}"
	if [ ! -d "${TREE}/.git" ]; then
		git init -q "${TREE}"
		git -C "${TREE}" remote add origin "${COREBOOT_REPO}"
	fi
	if ! git -C "${TREE}" cat-file -e "${COREBOOT_COMMIT}^{commit}" 2>/dev/null; then
		git -C "${TREE}" fetch -q --depth 1 origin "${COREBOOT_COMMIT}" \
			|| die "coreboot ${COREBOOT_COMMIT}: fetch da ${COREBOOT_REPO} fallito"
	fi
	# Di nuovo al commit pinnato: via le patch di un giro precedente e i file
	# nuovi che avevano creato. Restano le build delle varianti, il crossgcc e
	# il workspace di EDK2 (ignorati, o qui sotto in info/exclude).
	git -C "${TREE}" am --abort >/dev/null 2>&1 || true
	git -C "${TREE}" checkout -q --force --detach "${COREBOOT_COMMIT}"
	{
		printf '%s\n' '/build-*/' "/${IPXE_SUBDIR}/"
		board_trees | sed 's|^\(.*\)$|/\1/|'
	} > "${TREE}/.git/info/exclude"
	git -C "${TREE}" clean -q -fd

	say "submodule"
	local s name path url paths=()
	for s in "${SUBMODULES[@]}"; do
		read -r name path url <<< "${s}"
		git -C "${TREE}" config "submodule.${name}.url" "${url}"
		paths+=("${path}")
	done
	# --checkout anche per quelli con update = none (intel-microcode)
	git -C "${TREE}" submodule update -q --init --checkout --depth 1 -- "${paths[@]}" \
		|| die "submodule: fetch dai mirror GitHub fallito"
	git -C "${TREE}" submodule status -- "${paths[@]}"

	say "patch"
	local p n=0
	while read -r p; do
		[ -f "${O}/patches/${p}" ] || die "patches/series: ${p} non c'e'"
		if ! git -C "${TREE}" am -q --committer-date-is-author-date "${O}/patches/${p}"; then
			git -C "${TREE}" am --abort >/dev/null 2>&1 || true
			die "${p} non applica su coreboot ${COREBOOT_COMMIT:0:12}"
		fi
		n=$((n + 1))
	done < <(series)
	echo "  ${n} patch di patches/series"
	for p in "${WITH[@]}"; do
		if ! git -C "${TREE}" am -q --committer-date-is-author-date "${O}/patches/optional/${p}.patch"; then
			git -C "${TREE}" am --abort >/dev/null 2>&1 || true
			die "patches/optional/${p}.patch non applica sopra la serie"
		fi
		echo "  + patches/optional/${p}.patch"
	done
	git -C "${TREE}" log --oneline -1

	say "blob"
	local sums src dst
	while read -r sums; do
		(cd "${O}/$(dirname "${sums}")" && sha256sum --quiet -c "$(basename "${sums}")") \
			|| die "${sums}: i file non corrispondono"
	done < <(board_sums)
	(cd "${O}/assets" && sha256sum --quiet -c SHA256SUMS) || die "assets/: i file non corrispondono a SHA256SUMS"
	while read -r p; do rm -rf "${TREE:?}/${p}"; done < <(board_trees)
	while read -r src dst; do
		mkdir -p "$(dirname "${TREE}/${dst}")"
		cp "${O}/${src}" "${TREE}/${dst}"
		echo "  ${dst}"
	done < <(tree_files)
	cp "${O}/${OPVK_FILE}" "${TREE}/${OPVK_TREE}"
	echo "  ${OPVK_TREE}"

	prepare_edk2
	prepare_ipxe
	prepare_csmwrap
	state > "${STAMP}"
}

# iPXE al commit del Makefile di coreboot (IPXE_STABLE), dal mirror GitHub:
# un clone intero, con i tag, nella cartella dove il Makefile lo cerca (lo
# clonerebbe da git.ipxe.org); il ramo master che il suo checkout vuole
prepare_ipxe() {
	local d="${TREE}/${IPXE_SUBDIR}" commit
	commit="$(sed -n 's/^STABLE_COMMIT_ID=\([0-9a-f]\{40\}\)$/\1/p' "${TREE}/payloads/external/iPXE/Makefile")"
	[ -n "${commit}" ] || die "payloads/external/iPXE/Makefile: STABLE_COMMIT_ID non trovato"
	[ "${commit}" = "${IPXE_COMMIT}" ] \
		|| die "iPXE: coreboot ${COREBOOT_DESCRIBE} vuole ${commit:0:12}, IPXE_COMMIT e' ${IPXE_COMMIT:0:12}: aggiornare IPXE_COMMIT"
	say "iPXE ${commit:0:12}"
	if [ ! -d "${d}/.git" ]; then
		rm -rf "${d}"
		git clone -q "${IPXE_REPO}" "${d}" || die "iPXE: clone da ${IPXE_REPO} fallito"
	fi
	if ! git -C "${d}" cat-file -e "${commit}^{commit}" 2>/dev/null; then
		git -C "${d}" fetch -q origin || die "iPXE: fetch da ${IPXE_REPO} fallito"
	fi
	git -C "${d}" checkout -q --force -B master "${commit}" || die "iPXE: ${commit} non c'e' in ${IPXE_REPO}"
	git -C "${d}" clean -q -fdx
	echo "  $(git -C "${d}" describe --tags --always --long --abbrev=1 --match 'v*')"
}

# CSMWrap al commit pinnato, i submodule ai loro, compilato con il
# compilatore del sistema (il suo GNUmakefile vuole gcc e nasm, SeaBIOS
# python3 e xxd) in WORK/csmwrap; il binario in w541/ dell'albero
prepare_csmwrap() {
	local d="${WORK}/csmwrap" t
	say "CSMWrap ${CSMWRAP_COMMIT:0:12}"
	for t in gcc nasm python3 xxd; do
		command -v "${t}" > /dev/null || die "CSMWrap: serve ${t}"
	done
	if [ ! -d "${d}/.git" ]; then
		rm -rf "${d}"
		git clone -q --filter=blob:none --no-checkout "${CSMWRAP_REPO}" "${d}" \
			|| die "CSMWrap: clone da ${CSMWRAP_REPO} fallito"
	fi
	if ! git -C "${d}" cat-file -e "${CSMWRAP_COMMIT}^{commit}" 2>/dev/null; then
		git -C "${d}" fetch -q origin || die "CSMWrap: fetch da ${CSMWRAP_REPO} fallito"
	fi
	git -C "${d}" checkout -q --force --detach "${CSMWRAP_COMMIT}" || die "CSMWrap: ${CSMWRAP_COMMIT} non c'e'"
	make_csmwrap "${WORK}/${CSMWRAP_NAME}"
	local t
	while read -r t; do
		cp "${WORK}/${CSMWRAP_NAME}" "${TREE}/${t}/${CSMWRAP_NAME}"
		echo "  ${t}/${CSMWRAP_NAME} ($(stat -c%s "${TREE}/${t}/${CSMWRAP_NAME}") byte, SeaBIOS $(git -C "${d}/seabios" rev-parse --short=7 HEAD))"
	done < <(board_trees)
}
# CSMWrap da capo in WORK/csmwrap (l'albero e i submodule puliti), il
# binario in $1; prepare e repro, con il PATH del sistema (non il crossgcc)
make_csmwrap() {
	local d="${WORK}/csmwrap"
	git -C "${d}" clean -q -fdx
	git -C "${d}" submodule update -q --init --force --depth 1 || die "CSMWrap: submodule"
	git -C "${d}" submodule foreach -q 'git clean -q -fdx'
	if ! make -C "${d}" -j"${JOBS}" BUILD_VERSION="${CSMWRAP_COMMIT:0:7}" > "${d}/build.log" 2>&1; then
		failure_report "CSMWrap" "${d}/build.log"
		die "CSMWrap: build fallita (${d}/build.log)"
	fi
	[ -s "${d}/bin-x86_64/csmwrap.efi" ] || die "CSMWrap: bin-x86_64/csmwrap.efi non c'e'"
	cp "${d}/bin-x86_64/csmwrap.efi" "$1"
}
# iPXE da capo alla prossima build: via oggetti e ipxe.rom (il Makefile di
# coreboot ricompila solo cio' che e' cambiato, e la variante dopo la prima
# riuserebbe gli oggetti della prima)
clean_ipxe() {
	git -C "${TREE}/${IPXE_SUBDIR}" clean -q -fdx
}
# Il payload (UEFIPAYLOAD.fd) di una variante vale per l'altra: i due .config
# differiscono solo nella RAM init, nel nome e nel GUID dell'ESRT, e il
# payload non dipende da quelle righe. Il GUID lo legge dalla tabella di
# coreboot a ogni avvio (edk2/0033); FmpDxe ha il FILE_GUID di
# CONFIG_EDK2_CAPSULE_MAIN_FW_GUID (patch 0135), uguale nei due defconfig.
# Allora la FD della variante gia' costruita va in build-<variante>, e make
# non la rifa' (-o: ne' iPXE, che ci sta dentro): EDK2 una volta per build.
# Ogni altra differenza tra i .config ricostruisce tutto, da capo.
PAYLOAD_FREE_RE='^(# )?CONFIG_(LOCALVERSION|PAYLOAD_FILE|DRIVERS_EFI_MAIN_FW_GUID|DCACHE_RAM_SIZE|DCACHE_BSP_STACK_SIZE|DCACHE_RAM_MRC_VAR_SIZE|HAVE_MRC|MRC_FILE|USE_NATIVE_RAMINIT|HASWELL_NRI_MEMORY_TEST|HASWELL_NRI_ROUND_TRIP|HASWELL_NRI_WRITE_VREF|HASWELL_NRI_MARGIN_CHECK|HASWELL_NRI_MARGIN_CHECK_RETRAIN|HASWELL_NRI_2D_TIMING|HASWELL_NRI_COMMAND_VREF|HASWELL_NRI_MEMORY_PROFILE|HASWELL_NRI_READ_VREF|HASWELL_NRI_OPT_PARAMS|HASWELL_NRI_TURNAROUND|USE_BROADWELL_MRC|HASWELL_HIDE_PEG_FROM_MRC|HAVE_DEBUG_RAM_SETUP|DEBUG_RAM_SETUP)[= ]'
# Prima della build della variante $1 (dopo variant_config): il payload
# della variante $2, se c'e' e vale anche per $1, con le opzioni di make in
# MK_EXTRA; se no iPXE pulito, per ricompilare tutto
before_build() {
	local v="$1" from="${2:-}"
	MK_EXTRA=()
	if [ -n "${from}" ] && [ -f "${TREE}/build-$(bkey "${from}")/UEFIPAYLOAD.fd" ] \
		&& cmp -s <(grep -Ev "${PAYLOAD_FREE_RE}" "${TREE}/build-$(bkey "${from}")/.config") \
			<(grep -Ev "${PAYLOAD_FREE_RE}" "${TREE}/build-$(bkey "${v}")/.config"); then
		echo "  ok  ${v}: il payload e' quello di ${from} (i .config uguali fuori dalla RAM init, dal nome e dal GUID)"
		cp "${TREE}/build-$(bkey "${from}")/UEFIPAYLOAD.fd" "${TREE}/build-$(bkey "${v}")/UEFIPAYLOAD.fd"
		MK_EXTRA=(-o "build-$(bkey "${v}")/UEFIPAYLOAD.fd")
	else
		[ -z "${from}" ] || echo "  !!  ${v}: i .config diversi fuori dalla RAM init, dal nome e dal GUID: payload ricostruito"
		clean_ipxe
	fi
}
# I compilatori, nel file del layout, per chi rifa' la build: coreboot con
# il crossgcc (il suo pin ne fissa le versioni), il payload, iPXE e CSMWrap
# con gcc e binutils del sistema
toolchain_line() {
	local cb os
	if [ "${TOOLCHAIN}" = crossgcc ]; then
		cb="$("${XGCC}/bin/i386-elf-gcc" --version | head -n 1)"
	else
		cb="$(gcc --version | head -n 1), --toolchain host"
	fi
	os="$(sed -n 's/^PRETTY_NAME="\{0,1\}\([^"]*\)"\{0,1\}$/\1/p' /etc/os-release 2>/dev/null || true)"
	printf 'toolchain: coreboot %s; EDK2, iPXE and CSMWrap %s, %s%s\n' "${cb}" \
		"$(gcc --version | head -n 1)" "$(ld --version | head -n 1)" "${os:+ (${os})}"
}

# Il commit $2 nel clone $1: c'e' gia', o arriva dal suo remote (un fetch;
# in un clone parziale anche per hash, finche' GitHub lo tiene), se no dal
# mirror $3, per il suo tag pin-<12 cifre> o per hash. Il mirror e' sempre il
# secondo remote, e in un clone parziale anche promisor: i file di un commit
# che c'e' gia' possono mancare, e arrivare solo da li'. Niente richieste di
# credenziali (un repository sparito da GitHub risponde 401). Vero se alla
# fine il commit c'e'
pinned_commit() {
	local dir="$1" rev="$2" mirror="$3" tag="pin-${2:0:12}" filter
	local -x GIT_TERMINAL_PROMPT=0
	git -C "${dir}" remote remove ourobios-mirror 2>/dev/null || true
	git -C "${dir}" remote add ourobios-mirror "${mirror}" || return 1
	filter="$(git -C "${dir}" config --get remote.origin.partialclonefilter || true)"
	if [ -n "${filter}" ]; then
		git -C "${dir}" config remote.ourobios-mirror.promisor true
		git -C "${dir}" config remote.ourobios-mirror.partialclonefilter "${filter}"
	fi
	git -C "${dir}" cat-file -e "${rev}^{commit}" 2>/dev/null && return 0
	git -C "${dir}" fetch -q origin 2>/dev/null || true
	git -C "${dir}" cat-file -e "${rev}^{commit}" 2>/dev/null && return 0
	echo "  ${rev:0:12} non e' piu' in $(git -C "${dir}" remote get-url origin): dal mirror ${mirror}"
	git -C "${dir}" fetch -q ourobios-mirror "+refs/tags/${tag}:refs/tags/${tag}" 2>/dev/null \
		|| git -C "${dir}" fetch -q ourobios-mirror "${rev}" 2>/dev/null || return 1
	git -C "${dir}" cat-file -e "${rev}^{commit}" 2>/dev/null
}

# LVGL a LVGL_COMMIT nel submodule di LvglPkg $1, dove git submodule update
# ha messo il commit di LvglPkg: un clone parziale come il submodule, i file
# del commit arrivano con il checkout. Il commit e' sul ramo LVGL_BRANCH,
# non su master: lo si chiede per hash, al remote del submodule o, se non
# lo da', a LVGL_REPO. Poi il gitlink nell'indice di LvglPkg: il "git
# submodule update --init --checkout --recursive" che il Makefile di
# coreboot fa nell'EDK2 di MrChromebox segue l'indice, e lascia LVGL dov'e'
# invece di riportarlo al commit di LvglPkg
lvgl_pin() {
	local d="$1/Library/LvglLib/lvgl"
	local -x GIT_TERMINAL_PROMPT=0
	[ -e "${d}/.git" ] || die "LvglPkg: senza il submodule di LVGL in ${d}"
	if ! git -C "${d}" cat-file -e "${LVGL_COMMIT}^{commit}" 2>/dev/null; then
		git -C "${d}" fetch -q --filter=blob:none origin "${LVGL_COMMIT}" 2>/dev/null \
			|| git -C "${d}" fetch -q --filter=blob:none "${LVGL_REPO}" "${LVGL_COMMIT}" \
			|| die "LVGL: ${LVGL_COMMIT:0:12} (${LVGL_BRANCH}) non arriva ne' dal submodule ne' da ${LVGL_REPO}"
	fi
	git -C "${d}" checkout -q --force --detach "${LVGL_COMMIT}" || die "LVGL: ${LVGL_COMMIT:0:12}"
	git -C "${d}" clean -q -fd
	git -C "$1" update-index --cacheinfo "160000,${LVGL_COMMIT},Library/LvglLib/lvgl" \
		|| die "LvglPkg: il gitlink di LVGL a ${LVGL_COMMIT:0:12}"
}

# EDK2 al commit dei defconfig, i submodule ai loro commit, poi le patch
# applicate come modifiche: patches/edk2 sull'albero, patches/lvglpkg sul
# submodule LvglPkg. Il clone e' parziale (--filter=blob:none): la storia
# senza il contenuto dei file, che arriva solo per i commit pinnati. EDK2 e
# LvglPkg, che MrChromebox riscrive, vengono dai mirror del progetto quando
# il loro repository non ha piu' il commit pinnato (o non c'e' piu').
# Le cartelle di include che i .dec dei pacchetti di EDK2 nell'albero $1
# elencano nei submodule lasciati fuori (gli altri argomenti: i submodule
# presi): vuote, nei percorsi dei submodule non inizializzati. BaseTools
# si ferma su una cartella che non c'e' ("error 000E"), anche se nessun
# modulo la usa
edk2_dec_includes() {
	python3 - "$@" <<-'EOF' || die "EDK2: cartelle di include dei .dec ($1)"
		import os, subprocess, sys
		root, active = sys.argv[1], sys.argv[2:]
		paths = subprocess.run(["git", "-C", root, "config", "-f", ".gitmodules", "--get-regexp", r"^submodule\..*\.path$"],
		                       capture_output=True, text=True, check=True).stdout.split()[1::2]
		off = [p for p in paths if p not in active]
		made = 0
		for dec in sorted(d for d in os.listdir(root) if os.path.isfile(os.path.join(root, d, d + ".dec"))):
		    section = None
		    for line in open(os.path.join(root, dec, dec + ".dec"), errors="replace"):
		        line = line.split("#")[0].strip()
		        if line.startswith("["):
		            section = line.lower()
		            continue
		        if not line or section is None or not section.startswith("[includes"):
		            continue
		        rel = os.path.join(dec, line.split("|")[0].strip())
		        if any(rel == s or rel.startswith(s + "/") for s in off) and not os.path.isdir(os.path.join(root, rel)):
		            os.makedirs(os.path.join(root, rel))
		            made += 1
		print("  %d cartelle di include dei .dec nei submodule lasciati fuori" % made)
	EOF
}

# L'EDK2 dei defconfig: il package su TianoCore (la sua cartella, con
# patches/tianocore sull'albero del tag), o l'EDK2 di MrChromebox al loro
# commit
prepare_edk2() {
	local rev
	rev="$(edk2_rev)"
	[ -n "${rev}" ] || die "$(board_defconfig "${BOARD_VARIANTS[0]}"): CONFIG_EDK2_TAG_OR_REV non e' un commit intero"
	if [ "$(edk2_base)" = package ]; then
		[ "${rev}" = "${EDK2_UPSTREAM_COMMIT}" ] \
			|| die "$(board_defconfig "${BOARD_VARIANTS[0]}"): il package e' su ${EDK2_UPSTREAM_TAG} (${EDK2_UPSTREAM_COMMIT:0:12}), non su ${rev:0:12}"
		prepare_edk2_upstream
		edk2_upstream_carry
		edk2_package
	else
		prepare_edk2_mrchromebox "${rev}"
	fi
}

# BaseTools compilati da un altro commit dell'albero EDK2 $1 (era al commit
# $2, ora e' a $3): i file ignorati di BaseTools, gli strumenti in C e le
# loro dipendenze (.d), che nominano header che il commit nuovo puo' non
# avere, e make si ferma ("No rule to make target": tornando da
# edk2-stable202611 a edk2-stable202608, Acpi67.h). Via quando il commit
# cambia; il Makefile del payload li ricompila
edk2_basetools_clean() {
	if [ -n "$2" ] && [ "$2" != "$3" ]; then
		git -C "$1" clean -q -fdX -- BaseTools
		echo "  BaseTools compilati a ${2:0:12} tolti (ora ${3:0:12})"
	fi
}

# L'EDK2 di MrChromebox al commit $1 con patches/edk2 e LvglPkg con
# patches/lvglpkg (sotto)
prepare_edk2_mrchromebox() {
	local rev="$1" p n lvgl others old
	# la sua cartella, anche quando EDK2_DIR e' l'albero di TianoCore del
	# package (edk2-parity)
	local EDK2_DIR="${TREE}/${EDK2_SUBDIR}"
	say "EDK2 di MrChromebox ${rev:0:12}"
	if [ ! -d "${EDK2_DIR}/.git" ]; then
		rm -rf "${EDK2_DIR}"
		mkdir -p "$(dirname "${EDK2_DIR}")"
		git clone -q --filter=blob:none --no-checkout "${EDK2_REPO}" "${EDK2_DIR}" || {
			rm -rf "${EDK2_DIR}"
			git clone -q --filter=blob:none --no-checkout "${EDK2_MIRROR}" "${EDK2_DIR}"
		} || die "EDK2: clone da ${EDK2_REPO} e da ${EDK2_MIRROR} fallito"
	fi
	pinned_commit "${EDK2_DIR}" "${rev}" "${EDK2_MIRROR}" \
		|| die "EDK2: ${rev:0:12} non c'e' ne' in ${EDK2_REPO} ne' in ${EDK2_MIRROR}"
	# Di nuovo al commit pinnato: via le patch di un giro precedente, i file
	# nuovi che avevano creato e il Logo.bmp che riscrive la build. Restano i
	# file ignorati (BaseTools compilati), se il commit e' quello di prima
	old="$(git -C "${EDK2_DIR}" rev-parse -q --verify 'HEAD^{commit}' 2> /dev/null || true)"
	git -C "${EDK2_DIR}" checkout -q --force --detach "${rev}" || die "EDK2: ${rev} non c'e' in ${EDK2_REPO}"
	git -C "${EDK2_DIR}" clean -q -fd
	edk2_basetools_clean "${EDK2_DIR}" "${old}" "${rev}"
	# Solo i submodule della lista sono attivi: via i submodule.<nome>.active
	# che un init di tutti (prima di rc19) aveva scritto uno per uno, perche'
	# vincono sul pathspec di submodule.active
	git -C "${EDK2_DIR}" config --unset-all submodule.active 2>/dev/null || true
	for p in $(git -C "${EDK2_DIR}" config --name-only --get-regexp '^submodule\..*\.active$' 2>/dev/null); do
		git -C "${EDK2_DIR}" config --unset-all "${p}"
	done
	for p in "${EDK2_SUBMODULES[@]}"; do
		git -C "${EDK2_DIR}" config --add submodule.active "${p}"
		# Nel percorso di un submodule da prendere ci puo' essere la cartella
		# di include vuota lasciata da un giro con un'altra lista (sotto):
		# il clone non parte in una cartella piena
		[ -e "${EDK2_DIR}/${p}/.git" ] || rm -rf "${EDK2_DIR:?}/${p}"
	done
	# OpenSSL e brotli dai loro progetti, che non riscrivono la storia;
	# LvglPkg, di MrChromebox come EDK2, dal mirror se il suo repository non ha
	# piu' il commit pinnato o non c'e' piu' (l'URL del mirror solo per quel
	# comando, non nel .git/config)
	others=()
	for p in "${EDK2_SUBMODULES[@]}"; do [ "${p}" = LvglPkg ] || others+=("${p}"); done
	git -C "${EDK2_DIR}" submodule update -q --init --force --filter=blob:none "${others[@]}" \
		|| die "EDK2: submodule"
	if ! GIT_TERMINAL_PROMPT=0 git -C "${EDK2_DIR}" submodule update -q --init --force --filter=blob:none LvglPkg; then
		lvgl="$(git -C "${EDK2_DIR}" ls-tree HEAD LvglPkg | awk '{print $3}')"
		[ -n "${lvgl}" ] || die "EDK2: submodule LvglPkg"
		if [ -e "${EDK2_DIR}/LvglPkg/.git" ]; then
			pinned_commit "${EDK2_DIR}/LvglPkg" "${lvgl}" "${LVGLPKG_MIRROR}" \
				|| die "EDK2: LvglPkg ${lvgl:0:12} non c'e' ne' nel suo repository ne' in ${LVGLPKG_MIRROR}"
			git -C "${EDK2_DIR}" submodule update -q --init --force --filter=blob:none LvglPkg \
				|| die "EDK2: submodule LvglPkg"
		else
			GIT_TERMINAL_PROMPT=0 git -C "${EDK2_DIR}" -c submodule.LvglPkg.url="${LVGLPKG_MIRROR}" \
				submodule update -q --init --force --filter=blob:none LvglPkg \
				|| die "EDK2: LvglPkg ne' dal suo repository ne' da ${LVGLPKG_MIRROR}"
		fi
	fi
	# dentro OpenSSL nessun submodule (un pathspec che non c'e'); LvglPkg
	# con la sua LVGL
	git -C "${EDK2_DIR}/CryptoPkg/Library/OpensslLib/openssl" config submodule.active "__none__"
	for p in $(git -C "${EDK2_DIR}/CryptoPkg/Library/OpensslLib/openssl" config --name-only --get-regexp '^submodule\..*\.active$' 2>/dev/null); do
		git -C "${EDK2_DIR}/CryptoPkg/Library/OpensslLib/openssl" config --unset-all "${p}"
	done
	git -C "${EDK2_DIR}/LvglPkg" submodule update -q --init --force --filter=blob:none || die "EDK2: LvglPkg/lvgl"
	lvgl_pin "${EDK2_DIR}/LvglPkg"
	git -C "${EDK2_DIR}" submodule foreach -q --recursive 'git clean -q -fd'
	[ -d "${EDK2_DIR}/LvglPkg/.git" ] || [ -f "${EDK2_DIR}/LvglPkg/.git" ] || die "EDK2: senza il submodule LvglPkg"
	# Le cartelle di include che i .dec dei pacchetti elencano nei submodule
	# lasciati fuori (mipisyst, mbedtls, libspdm...): BaseTools si ferma su
	# una cartella che non c'e' ("error 000E"), anche se nessun modulo la
	# usa. Vuote, nei percorsi dei submodule non inizializzati
	edk2_dec_includes "${EDK2_DIR}" "${EDK2_SUBMODULES[@]}"
	echo "  submodule: ${EDK2_SUBMODULES[*]}, LvglPkg/Library/LvglLib/lvgl (LVGL ${LVGL_DESCRIBE})"

	# --whitespace=nowarn: le righe CRLF dei file di EDK2 per git apply sono
	# spazi in fondo alla riga
	n=0
	while read -r p; do
		[ -f "${O}/patches/edk2/${p}" ] || die "patches/edk2/series: ${p} non c'e'"
		git -C "${EDK2_DIR}" apply --whitespace=nowarn "${O}/patches/edk2/${p}" \
			|| die "patches/edk2/${p} non applica su EDK2 ${rev:0:12}"
		n=$((n + 1))
	done < <(series edk2)
	echo "  ${n} patch di patches/edk2/series"
	n=0
	while read -r p; do
		[ -f "${O}/patches/lvglpkg/${p}" ] || die "patches/lvglpkg/series: ${p} non c'e'"
		git -C "${EDK2_DIR}/LvglPkg" apply --whitespace=nowarn "${O}/patches/lvglpkg/${p}" \
			|| die "patches/lvglpkg/${p} non applica su LvglPkg $(git -C "${EDK2_DIR}/LvglPkg" rev-parse --short=12 HEAD)"
		n=$((n + 1))
	done < <(series lvglpkg)
	echo "  ${n} patch di patches/lvglpkg/series (LvglPkg $(git -C "${EDK2_DIR}/LvglPkg" rev-parse --short=12 HEAD))"

	# I font della schermata di aggiornamento (edk2/0026): i Montserrat di
	# LvglPkg, solo i glifi che usa (tools/ui-font.py)
	python3 "${O}/tools/ui-font.py" "${EDK2_DIR}/${UI_FONT_LVGL}" "${EDK2_DIR}/${UI_FONT_OUT}" \
		|| die "tools/ui-font.py: i font della schermata di aggiornamento non si fanno"
	echo "  ${UI_FONT_OUT} da ${UI_FONT_LVGL}"
}

# I sorgenti del crossgcc in util/crossgcc/tarballs/ prima di buildgcc, che
# poi li trova li' e li riverifica. Per ognuno l'URL di buildgcc, poi
# ftp.gnu.org al posto di ftpmirror.gnu.org (rimanda a un mirror a caso, a
# volte irraggiungibile dai runner di GitHub), poi il mirror di coreboot; il
# checksum e' quello di util/crossgcc/sum/.
seed_tarballs() {
	local cg="${TREE}/util/crossgcc" vars pkg file base mirror sum url last got
	mkdir -p "${cg}/tarballs"
	# solo le assegnazioni semplici di buildgcc: versioni, archivi, URL
	vars="$(sed -n -e '/^[A-Z_]*_VERSION=/p' -e '/^[A-Z_]*_ARCHIVE=/p' \
		-e '/^[A-Z_]*_BASE_URL=/p' -e '/^COREBOOT_MIRROR_URL=/p' "${cg}/buildgcc")"
	while read -r pkg file base mirror; do
		[ -n "${file}" ] && [ -n "${base}" ] || die "crossgcc: ${pkg} non trovato in buildgcc"
		[ -f "${cg}/sum/${file}.cksum" ] || die "crossgcc: manca sum/${file}.cksum"
		sum="$(cut -d' ' -f1 "${cg}/sum/${file}.cksum")"
		if [ -f "${cg}/tarballs/${file}" ] && [ "$(sha1sum < "${cg}/tarballs/${file}" | cut -d' ' -f1)" = "${sum}" ]; then
			echo "  ${file} gia' scaricato"
			continue
		fi
		got=no
		last=""
		for url in "${base}/${file}" "${base/#https:\/\/ftpmirror.gnu.org\//https://ftp.gnu.org/gnu/}/${file}" "${mirror}/${file}"; do
			[ "${url}" != "${last}" ] || continue
			last="${url}"
			if curl -fsSL --retry 3 --retry-delay 10 --connect-timeout 30 --max-time 1800 \
				-o "${cg}/tarballs/${file}.part" "${url}" \
				&& [ "$(sha1sum < "${cg}/tarballs/${file}.part" | cut -d' ' -f1)" = "${sum}" ]; then
				mv "${cg}/tarballs/${file}.part" "${cg}/tarballs/${file}"
				echo "  ${file} da ${url}"
				got=yes
				break
			fi
			echo "  ${file}: ${url} non va (download o checksum)"
		done
		rm -f "${cg}/tarballs/${file}.part"
		[ "${got}" = yes ] || die "crossgcc: ${file} non si scarica da nessun mirror"
	done < <(
		eval "${vars}"
		for pkg in GMP MPFR MPC BINUTILS GCC NASM IASL; do
			a="${pkg}_ARCHIVE"
			u="${pkg}_BASE_URL"
			echo "${pkg} ${!a:-} ${!u:-} ${COREBOOT_MIRROR_URL:-}"
		done
	)
}

xgcc_ok() {
	local t
	for t in i386-elf-gcc i386-elf-gnatbind iasl nasm; do
		[ -x "${XGCC}/bin/${t}" ] || return 1
	done
}

cmd_toolchain() {
	local t
	if [ "${TOOLCHAIN}" = host ]; then
		say "toolchain del sistema (solo prove)"
		for t in gcc gnatbind iasl nasm; do
			command -v "${t}" >/dev/null || die "${t} non trovato: con --toolchain host servono gcc, GNAT, iasl e nasm"
		done
		gcc --version | head -1
		gnatbind --version 2>/dev/null | head -1 || true
		return 0
	fi
	if xgcc_ok; then
		say "crossgcc gia' pronto"
		"${XGCC}/bin/i386-elf-gcc" --version | head -1
		return 0
	fi
	[ -d "${TREE}/util/crossgcc" ] || die "prima tools/build.sh prepare"
	say "sorgenti del crossgcc"
	seed_tarballs
	say "crossgcc i386 + Ada, iasl, nasm (lungo: 30-60 minuti)"
	# BUILD_LANGUAGES esplicito: senza GNAT buildgcc si ferma, invece di fare
	# un compilatore solo C che poi non compila libgfxinit
	local log="${WORK}/crossgcc.log" logs d
	if ! make -C "${TREE}" crossgcc-i386 CPUS="${JOBS}" BUILD_LANGUAGES=c,ada UPDATED_SUBMODULES=1 2>&1 \
		| tee "${log}"; then
		# il log di make e quello del pacchetto che si e' fermato
		logs=("${log}")
		for d in "${TREE}"/util/crossgcc/build-*; do
			if [ -f "${d}/.failed" ]; then logs+=("${d}/build.log"); fi
		done
		failure_report "crossgcc" "${logs[@]}"
		die "crossgcc: build fallita (${log}, util/crossgcc/build-*/build.log nell'albero)"
	fi
	xgcc_ok || die "crossgcc incompleto in ${XGCC}/bin"
	"${XGCC}/bin/i386-elf-gcc" --version | head -1
}

# La chiave della cache: cosa costruisce buildgcc (script, versioni e checksum
# dei sorgenti, patch) e il sistema che lo costruisce
cmd_toolchain_key() {
	[ -f "${TREE}/util/crossgcc/buildgcc" ] || die "prima tools/build.sh prepare"
	local h os
	h="$(cd "${TREE}/util/crossgcc" \
		&& find buildgcc Makefile sum patches -type f -print0 | LC_ALL=C sort -z \
		| xargs -0 sha256sum | sha256sum | cut -c1-16)"
	# shellcheck disable=SC1091
	os="$(. /etc/os-release && echo "${ID}${VERSION_ID:-}")"
	echo "crossgcc-i386-ada-${os}-${h}"
}

# .config della variante $1 dal suo defconfig, e il controllo: ogni riga
# CONFIG_ del defconfig deve esserci uguale (un simbolo con le dipendenze non
# soddisfatte sparisce senza errori)
variant_config() {
	local v="$1" obj line sym have miss=0
	obj="build-$(bkey "$1")"
	: "${VBOOT_KEYS_REAL:=no}"
	rm -rf "${TREE:?}/${obj}"
	mkdir -p "${TREE}/${obj}"
	{
		if [ "${VBOOT_KEYS_REAL}" = yes ]; then
			cat "$(defconfig "${v}")"
		else
			grep -v -E '^CONFIG_VBOOT_(ROOT_KEY|RECOVERY_KEY|KERNEL_KEY|KEYBLOCK|FIRMWARE_PRIVKEY)=' \
				"$(defconfig "${v}")"
		fi | grep -v '^CONFIG_EDK2_CUSTOM_BUILD_PARAMS='
		echo "CONFIG_LOCALVERSION=\"$(localversion "${v}")\""
		echo "CONFIG_DRIVERS_EFI_MAIN_FW_VERSION=$(fw_version)"
		edk2_params "${v}"
		if [ "${TOOLCHAIN}" = host ]; then echo "CONFIG_ANY_TOOLCHAIN=y"; fi
		if [ "${VBOOT_KEYS_REAL}" != yes ]; then
			# senza la chiave del progetto: le chiavi di prova di vboot
			local k
			for k in ROOT_KEY:root_key.vbpubk RECOVERY_KEY:recovery_key.vbpubk \
				KERNEL_KEY:kernel_subkey.vbpubk KEYBLOCK:firmware.keyblock \
				FIRMWARE_PRIVKEY:firmware_data_key.vbprivk; do
				echo "CONFIG_VBOOT_${k%%:*}=\"\$(VBOOT_SOURCE)/tests/devkeys/${k#*:}\""
			done
		fi
	} > "${TREE}/${obj}/defconfig"
	mk "$(bkey "${v}")" defconfig KBUILD_DEFCONFIG="${obj}/defconfig" > "${TREE}/${obj}/defconfig.log" 2>&1 \
		|| { cat "${TREE}/${obj}/defconfig.log"; die "${v}: make defconfig fallito"; }
	while IFS= read -r line; do
		case "${line}" in CONFIG_*=*) ;; *) continue ;; esac
		grep -qxF -- "${line}" "${TREE}/${obj}/.config" && continue
		sym="${line%%=*}"
		have="$(grep -E "^(# )?${sym}[= ]" "${TREE}/${obj}/.config" || echo "non c'e'")"
		echo "  NO  ${line}  (nel .config: ${have})"
		miss=1
	done < "${TREE}/${obj}/defconfig"
	[ "${miss}" = 0 ] || die "${v}: il .config non ha tutto il defconfig (dipendenze non soddisfatte o simboli rinominati)"
	echo "  ok  ${v}: $(grep -c '^CONFIG_' "${TREE}/${obj}/defconfig") righe del defconfig nel .config"
}

cmd_config() {
	need_prepared
	local v
	for v in "${VARIANTS[@]}"; do
		say ".config ${v}"
		variant_config "${v}"
	done
}

# I file della variante $1 in dist/
collect() {
	local v="$1" b n
	b="${TREE}/build-$(bkey "$1")"
	n="$(romname "${v}")"
	cp "${b}/coreboot.rom" "${DIST}/${n}.rom"
	# i chip per un programmatore esterno (BOARD_CHIPS): sul W541
	# 0x000000-0x7FFFFF (IFD, GbE, ME e le regioni scrivibili, vuote) e
	# 0x800000-0xBFFFFF (FMAP e CBFS: tutto coreboot)
	local c name off size
	for c in "${BOARD_CHIPS[@]}"; do
		read -r name off size <<< "${c}"
		# dd, non tail | head: con pipefail il SIGPIPE di tail fermerebbe lo script
		dd if="${b}/coreboot.rom" of="${DIST}/${n}-${name}-chip.rom" bs=64K \
			iflag=skip_bytes,count_bytes skip="${off}" count="${size}" status=none \
			|| die "${v}: chip ${name} non estratto"
	done
	cp "${b}/.config" "${DIST}/${n}.config"
	{
		echo "${n}"
		echo "coreboot ${COREBOOT_DESCRIBE} (${COREBOOT_COMMIT}) + $(series | wc -l) patches (patches/series)"
		if [ "$(edk2_base)" = package ]; then
			echo "EDK2 $(edk2_rev) (TianoCore ${EDK2_UPSTREAM_TAG}) + $(series tianocore | wc -l) patches" \
				"(patches/tianocore/series) and edk2/OuroBiosPkg (from MrChromebox ${EDK2_MRCHROMEBOX_COMMIT})," \
				"LvglPkg ${LVGLPKG_COMMIT} + $(series lvglpkg | wc -l) patches (patches/lvglpkg/series)," \
				"LVGL ${LVGL_DESCRIBE} (${LVGL_COMMIT})"
		else
			echo "EDK2 $(edk2_rev) + $(series edk2 | wc -l) patches (patches/edk2/series)," \
				"LvglPkg + $(series lvglpkg | wc -l) patches (patches/lvglpkg/series)," \
				"LVGL ${LVGL_DESCRIBE} (${LVGL_COMMIT})"
		fi
		echo "iPXE ${IPXE_COMMIT}, CSMWrap ${CSMWRAP_COMMIT}" \
			"(SeaBIOS $(git -C "${WORK}/csmwrap/seabios" rev-parse HEAD 2>/dev/null || echo '?'))"
		toolchain_line
		local w
		for w in "${WITH[@]}"; do echo "+ patches/optional/${w}.patch"; done
		echo "CONFIG_LOCALVERSION=\"$(localversion "${v}")\""
		echo
		"${b}/cbfstool" "${b}/coreboot.rom" layout -w
		echo
		"${b}/cbfstool" "${b}/coreboot.rom" print -r COREBOOT
		echo
		"${b}/cbfstool" "${b}/coreboot.rom" print -r FW_MAIN_A
	} > "${DIST}/${n}-layout.txt"
}

# Il certificato di cui si fida la ROM appena costruita: quello compilato
# in FmpDxe (il PCD che scrive capsule_keys di payloads/external/edk2,
# nell'AutoGen.c della build di EDK2 della variante $1, nella cartella
# del FILE_GUID di FmpDxe: CONFIG_EDK2_CAPSULE_MAIN_FW_GUID, patch 0135)
# deve essere keys/capsule-signing.pem, e solo quello
check_trusted_cert() {
	local v="$1" guid build autogen
	guid="$(sed -n 's/^CONFIG_EDK2_CAPSULE_MAIN_FW_GUID="\(.*\)"$/\1/p' "${TREE}/build-$(bkey "${v}")/.config")"
	[ -n "${guid}" ] || die "${v}: CONFIG_EDK2_CAPSULE_MAIN_FW_GUID non nel .config"
	build=RELEASE
	if grep -qx 'CONFIG_EDK2_DEBUG=y' "${TREE}/build-$(bkey "${v}")/.config"; then build=DEBUG; fi
	autogen="${TREE}/payloads/external/edk2/workspace/Build/UefiPayloadPkgX64/${build}_GCC/X64/FmpDevicePkg/FmpDxe/${guid}/DEBUG/AutoGen.c"
	[ -f "${autogen}" ] || die "${v}: ${autogen#"${TREE}/"} non c'e': FmpDxe non costruito?"
	openssl x509 -in "${O}/${CAPSULE_CERT}" -outform der \
		| python3 -c '
import re, sys
src = open(sys.argv[1]).read()
m = re.search(r"PcdFmpDevicePkcs7CertBufferXdr\[\d*\]\s*=\s*\{([^}]*)\}", src)
pcd = bytes(int(x, 16) for x in re.findall(r"0x[0-9A-Fa-f]+", m.group(1))) if m else b""
der = sys.stdin.buffer.read()
# XDR: lunghezza a 32 bit big endian e certificato, allineati a 4 byte
sys.exit(0 if der and pcd[:4] == len(der).to_bytes(4, "big") and pcd[4:4 + len(der)] == der
         and len(pcd) <= 4 + len(der) + 3 else 1)' "${autogen}" \
		|| die "${v}: FmpDxe non si fida di ${CAPSULE_CERT} (o non solo di quello): ${autogen#"${TREE}/"}"
	echo "  ok  ${v}: FmpDxe si fida solo di ${CAPSULE_CERT}"
}

# La capsula della ROM $1 in $2, come quelle delle release: il manifest RMAP
# delle regioni che il payload puo' riscrivere ($8 e seguenti) e la firma
# PKCS#7 di GenerateCapsule di EDK2. $3 GUID, $4 versione, $5 minima, $6 la
# chiave privata con il suo certificato in un file, $7 il certificato. Il
# file intermedio sta accanto alla chiave. La usa anche update-test
generate_capsule() {
	local rom="$1" out="$2" guid="$3" fwv="$4" lsv="$5" signer="$6" cert="$7" r image rc=0 regions=()
	shift 7
	[ $# -gt 0 ] || return 1
	for r in "$@"; do regions+=(-r "${r}"); done
	image="$(dirname "${signer}")/image.bin"
	python3 "${EDK2_DIR}/UefiPayloadPkg/Tools/AppendRmapManifest.py" -o "${image}" \
		"${regions[@]}" "${rom}" > /dev/null || return 1
	PYTHONPATH="${EDK2_DIR}/BaseTools/Source/Python" python3 \
		"${EDK2_DIR}/BaseTools/Source/Python/Capsule/GenerateCapsule.py" -e -o "${out}" \
		--guid "${guid}" --fw-version "${fwv}" --lsv "${lsv}" --capflag PersistAcrossReset \
		--signer-private-cert "${signer}" --other-public-cert "${cert}" --trusted-public-cert "${cert}" \
		"${image}" || rc=1
	rm -f "${image}"
	return "${rc}"
}

# La capsula della variante $1 in dist/, firmata con CAPSULE_SIGNING_KEY e
# ricontrollata con tools/update.py info (GUID, versioni, regioni, immagine
# uguale alla ROM, firma valida per keys/capsule-signing.pem)
make_capsule() {
	local v="$1" n guid lsv fwv tmp f date repo
	n="${DIST}/$(romname "${v}")"
	guid="$(sed -n 's/^CONFIG_DRIVERS_EFI_MAIN_FW_GUID="\(.*\)"$/\1/p' "${TREE}/build-$(bkey "${v}")/.config")"
	lsv="$(sed -n 's/^CONFIG_DRIVERS_EFI_MAIN_FW_LSV=\(0x[0-9a-fA-F]*\)$/\1/p' "${TREE}/build-$(bkey "${v}")/.config")"
	fwv="$(fw_version)"
	[ -n "${guid}" ] && [ -n "${lsv}" ] || die "${v}: GUID o LSV mancanti nel .config"
	# la data del commit, non quella della build
	date="$(git -C "${O}" log -1 --format=%cs 2>/dev/null || date -u +%F)"
	repo="${GITHUB_REPOSITORY:-debianita22/ourobios}"
	tmp="$(mktemp -d)"
	chmod 700 "${tmp}"
	# la chiave privata solo in questa cartella e solo per GenerateCapsule
	(
		umask 077
		trap 'rm -rf "${tmp}"' EXIT
		printf '%s\n' "${CAPSULE_SIGNING_KEY}" > "${tmp}/key.pem"
		[ "$(openssl pkey -in "${tmp}/key.pem" -pubout 2>/dev/null)" = \
			"$(openssl x509 -in "${O}/${CAPSULE_CERT}" -noout -pubkey)" ] \
			|| die "CAPSULE_SIGNING_KEY non e' la chiave di ${CAPSULE_CERT}"
		cat "${tmp}/key.pem" "${O}/${CAPSULE_CERT}" > "${tmp}/signer.pem"
		generate_capsule "${n}.rom" "${n}.cap" "${guid}" "${fwv}" "${lsv}" "${tmp}/signer.pem" \
			"${O}/${CAPSULE_CERT}" "${BOARD_CAPSULE_REGIONS[@]}" \
			|| die "${v}: capsula non fatta (AppendRmapManifest.py o GenerateCapsule)"
		# il pacchetto fwupd: la capsula, il metainfo e la loro firma
		mkdir "${tmp}/cab"
		cp "${n}.cap" "${tmp}/cab/firmware.bin"
		python3 "${O}/tools/fwupd-cab.py" metainfo --board "${BOARD}" --variant "${v}" --guid "${guid}" \
			--version "$(fw_quad)" --date "${date}" \
			--url "https://github.com/${repo}/releases/tag/${VERSION}-$(flavour "${v}")" \
			> "${tmp}/cab/firmware.metainfo.xml" || die "${v}: metainfo fallito"
		for f in firmware.bin firmware.metainfo.xml; do
			(cd "${tmp}/cab" && jcat-tool self-sign firmware.jcat "${f}" --kind sha256 > /dev/null \
				&& jcat-tool sign firmware.jcat "${f}" "${O}/${CAPSULE_CERT}" "${tmp}/key.pem" > /dev/null) \
				|| die "${v}: jcat-tool fallito su ${f}"
		done
		python3 "${O}/tools/fwupd-cab.py" pack --date "${date}" -o "${n}.cab" \
			"${tmp}/cab/firmware.bin" "${tmp}/cab/firmware.metainfo.xml" "${tmp}/cab/firmware.jcat" \
			|| die "${v}: fwupd-cab.py pack fallito"
	) || exit 1
	chmod 644 "${n}.cap" "${n}.cab"
	python3 "${O}/tools/update.py" info --cert "${O}/${CAPSULE_CERT}" --rom "${n}.rom" \
		--guid "${guid}" --fw-version "${fwv}" --lsv "${lsv}" "${n}.cap" \
		|| die "${v}: la capsula non passa tools/update.py info"
	python3 "${O}/tools/update.py" info --cert "${O}/${CAPSULE_CERT}" --guid "${guid}" \
		--fw-version "${fwv}" --lsv "${lsv}" --same-as "${n}.cap" "${n}.cab" \
		|| die "${v}: il pacchetto fwupd non passa tools/update.py info"
}

# I metadati del remote fwupd (configs/fwupd/ourobios.conf) in dist/: i
# .cab di questa versione in dist/, di ogni board e variante costruita
# (anche da un roms prima, con un'altra --board), ciascuno con l'indirizzo
# che avra' nella sua release, e la firma jcat con CAPSULE_SIGNING_KEY. Li
# pubblica la release mrc (ci.sh publish); il remote li prende dall'ultima,
# releases/latest/download/
make_fwupd_metadata() {
	local b v n repo tmp args=() cabs=()
	repo="${GITHUB_REPOSITORY:-debianita22/ourobios}"
	for b in $(all_boards); do
		while read -r n v; do
			[ -f "${DIST}/${n}" ] || continue
			args+=(--cab "${DIST}/${n}" "https://github.com/${repo}/releases/download/${VERSION}-${v}/${n}")
			cabs+=("${DIST}/${n}")
		done < <(
			load_board "${b}"
			for v in "${BOARD_VARIANTS[@]}"; do
				printf '%s.cab %s\n' "$(romname "${v}")" "$(flavour "${v}")"
			done
		)
	done
	[ ${#cabs[@]} -gt 0 ] || die "metadati fwupd: nessun .cab di ${VERSION} in ${DIST}"
	rm -f "${DIST}/${FWUPD_METADATA}" "${DIST}/${FWUPD_METADATA}.jcat"
	python3 "${O}/tools/fwupd-cab.py" metadata -o "${DIST}/${FWUPD_METADATA}" "${args[@]}" \
		|| die "metadati fwupd non fatti (tools/fwupd-cab.py metadata)"
	tmp="$(mktemp -d)"
	chmod 700 "${tmp}"
	(
		umask 077
		trap 'rm -rf "${tmp}"' EXIT
		printf '%s\n' "${CAPSULE_SIGNING_KEY}" > "${tmp}/key.pem"
		cd "${DIST}"
		jcat-tool self-sign "${FWUPD_METADATA}.jcat" "${FWUPD_METADATA}" --kind sha256 > /dev/null \
			&& jcat-tool sign "${FWUPD_METADATA}.jcat" "${FWUPD_METADATA}" "${O}/${CAPSULE_CERT}" "${tmp}/key.pem" > /dev/null
	) || die "jcat-tool fallito sui metadati fwupd"
	chmod 644 "${DIST}/${FWUPD_METADATA}" "${DIST}/${FWUPD_METADATA}.jcat"
	python3 "${O}/tools/fwupd-cab.py" check-metadata --cert "${O}/${CAPSULE_CERT}" "${DIST}/${FWUPD_METADATA}" \
		"${cabs[@]}" || die "i metadati fwupd non passano tools/fwupd-cab.py check-metadata"
}

# La chiave privata degli slot (VBOOT_SIGNING_KEY, base64 di
# firmware_data_key.vbprivk) nel file $1, se e' quella di
# keys/vboot/firmware_data_key.vbpubk. Spazi, a capo e virgolette attorno,
# che un copia e incolla puo' aggiungere, non contano. Un errore dice solo
# lunghezze, conteggi e i caratteri estranei, mai la chiave
vboot_key_to() {
	local why
	why="$(umask 077; VBK="${VBOOT_SIGNING_KEY}" python3 - "$1" "${O}/keys/vboot/firmware_data_key.vbpubk" <<'EOF'
import base64, binascii, os, re, struct, subprocess, sys

def fail(msg):
    print(msg)
    sys.exit(1)

s = re.sub(r"[\s\u200b-\u200d\u2060\ufeff]+", "", os.environ["VBK"]).strip("\"'")
try:
    data = base64.b64decode(s, validate=True)
except (binascii.Error, ValueError):
    odd = sorted({c for c in s if not re.fullmatch(r"[A-Za-z0-9+/=]", c)})
    fail("%d caratteri senza spazi (attesi 3144), %d fuori dall'alfabeto base64 (%s)%s"
         % (len(s), sum(c in odd for c in s), " ".join("U+%04X" % ord(c) for c in odd[:8]) or "nessuno",
            ", non multiplo di 4" if len(s) % 4 else ""))
# vbprivk: l'algoritmo in un u64 (7: RSA-4096 con SHA-256), poi la chiave in DER
if len(data) < 16 or int.from_bytes(data[:8], "little") != 7 or data[8] != 0x30:
    fail("%d byte in base64, ma non una chiave privata vboot RSA-4096 (.vbprivk)" % len(data))
out = subprocess.run(["openssl", "rsa", "-inform", "DER", "-noout", "-modulus"],
                     input=data[8:], capture_output=True).stdout.decode()
m = re.search(r"Modulus=([0-9A-F]+)", out)
if not m:
    fail("%d byte in base64: la chiave RSA non si legge (troncata?)" % len(data))
# vbpubk: l'offset della chiave, poi parole a 32 bit: n, n0inv, il modulo little endian
pub = open(sys.argv[2], "rb").read()
off = struct.unpack_from("<I", pub, 0)[0]
words = struct.unpack_from("<I", pub, off)[0]
if int(m.group(1), 16) != int.from_bytes(pub[off + 8:off + 8 + 4 * words], "little"):
    fail("una chiave RSA-4096, ma non quella di keys/vboot/firmware_data_key.vbpubk")
open(sys.argv[1], "wb").write(data)
EOF
)" || die "VBOOT_SIGNING_KEY: ${why:-non valida} (base64 -w0 firmware_data_key.vbprivk, una riga; docs/vboot.md)"
}

# La chiave degli slot nell'albero, nella cartella di ogni board, per la
# build e solo per la build
VBOOT_PRIVKEYS=()
install_vboot_key() {
	local t
	[ ${#VBOOT_PRIVKEYS[@]} -eq 0 ] || return 0
	while read -r t; do VBOOT_PRIVKEYS+=("${TREE}/${t}/${VBOOT_PRIVKEY_NAME}"); done < <(board_trees)
	trap 'rm -f "${VBOOT_PRIVKEYS[@]}"' EXIT
	for t in "${VBOOT_PRIVKEYS[@]}"; do vboot_key_to "${t}"; done
	echo "  ok  VBOOT_SIGNING_KEY: la chiave di keys/vboot/firmware_data_key.vbpubk"
}

# Le chiavi di firma dell'ambiente, senza albero ne' build: un errore si vede
# nel primo minuto della CI, non dopo la toolchain (build.yml). Con --release
# devono esserci (CAPSULE_SIGNING_KEY con una versione vX.Y.Z)
cmd_keys() {
	say "chiavi di firma"
	# in un sottoshell: la trap della cartella temporanea non prende il
	# posto di quella di install_vboot_key (roms prima di keys)
	(
	local tmp
	tmp="$(mktemp -d)"
	chmod 700 "${tmp}"
	trap 'rm -rf "${tmp}"' EXIT
	if [ -n "${CAPSULE_SIGNING_KEY:-}" ]; then
		(umask 077; printf '%s\n' "${CAPSULE_SIGNING_KEY}" > "${tmp}/key.pem")
		[ "$(openssl pkey -in "${tmp}/key.pem" -pubout 2>/dev/null)" = \
			"$(openssl x509 -in "${O}/${CAPSULE_CERT}" -noout -pubkey)" ] \
			|| die "CAPSULE_SIGNING_KEY non e' la chiave di ${CAPSULE_CERT}"
		echo "  ok  CAPSULE_SIGNING_KEY: la chiave di ${CAPSULE_CERT}"
	elif [ "${RELEASE}" = yes ] && [ "$(fw_version)" != 0x00000000 ]; then
		die "--release ${VERSION}: senza CAPSULE_SIGNING_KEY niente capsula (docs/update.md)"
	else
		echo "  --  CAPSULE_SIGNING_KEY assente: niente capsula"
	fi
	if [ -n "${VBOOT_SIGNING_KEY:-}" ]; then
		vboot_key_to "${tmp}/firmware_data_key.vbprivk"
		echo "  ok  VBOOT_SIGNING_KEY: la chiave di keys/vboot/firmware_data_key.vbpubk"
	elif [ "${RELEASE}" = yes ]; then
		die "--release: senza VBOOT_SIGNING_KEY gli slot non si firmano con la chiave del progetto (docs/vboot.md)"
	else
		echo "  --  VBOOT_SIGNING_KEY assente: slot firmati con le chiavi di prova di vboot"
	fi
	) || exit $?
}

# Gli slot RW della ROM della variante $1 si verificano con la chiave root del
# suo GBB, e in una build con la chiave del progetto quella root e' la nostra
# The DSDT of a build, as preprocessed for iasl (build-x/dsdt.asl), compiled
# again at iasl's highest warning level (-w3, the build uses -w1 with -we):
# what coreboot's build does not report. Ignored: empty resource templates
# as in coreboot's Makefile.mk (3150), and "object is not referenced"
# (4089), which -w3 says of every name, field and method that only the OS
# reads or calls (PSWP, the EC fields, ...). Any other warning stops the
# build: from v1.6.0 there is none on any board. Remarks (2173, named
# objects in a method, which the BAR-at-the-moment methods create on
# purpose) do not count.
check_dsdt_w3() {
	local v="$1" b asl out n
	b="${TREE}/build-$(bkey "$1")"
	asl="${b}/dsdt.asl"
	[ -f "${asl}" ] || { echo "  dsdt.asl non c'e' in build-$(bkey "$1"): controllo iasl -w3 saltato"; return 0; }
	out="${b}/dsdt-w3.log"
	local iasl="${XGCC}/bin/iasl"
	if [ "${TOOLCHAIN}" = host ]; then iasl="$(command -v iasl)"; fi
	( cd "${b}" && "${iasl}" -w3 -vw 3150 -vw 4089 -p "${b}/dsdt-w3" dsdt.asl ) > "${out}" 2>&1 || true
	n="$(grep -c '^Warning' "${out}" || true)"
	rm -f "${b}/dsdt-w3.aml" "${b}/dsdt-w3.hex"
	if [ "${n}" = 0 ] && grep -q 'Compilation successful' "${out}"; then
		echo "  ok  DSDT con iasl -w3: nessun warning (4089 a parte)"
	else
		echo "  NO  DSDT con iasl -w3: ${n} warning (build-$(bkey "$1")/dsdt-w3.log):"
		grep -E -B1 '^(Warning|Error)' "${out}" | sed 's/^/    /' | head -n 40
		die "${v}: il DSDT ha warning con iasl -w3"
	fi
}

check_vboot() {
	local v="$1" b f out tmp
	b="${TREE}/build-$(bkey "$1")"
	f="${b}/util/futility/futility"
	[ -x "${f}" ] || die "${v}: futility non c'e' (${f#"${TREE}/"})"
	out="$("${f}" verify "${b}/coreboot.rom" 2>&1)" || { echo "${out}" | tail -n 20; die "${v}: futility verify fallito"; }
	[ "$(grep -c 'Body verification succeeded' <<< "${out}")" = 2 ] \
		|| { echo "${out}" | tail -n 20; die "${v}: non si verificano tutti e due gli slot"; }
	if [ "${VBOOT_KEYS_REAL}" = yes ]; then
		# gbb -g esporta tutta l'area della chiave root (con il riempimento
		# a 0xFF dopo la chiave): si confrontano i byte della chiave
		tmp="$(mktemp)"
		"${f}" gbb -g --rootkey="${tmp}" "${b}/coreboot.rom" > /dev/null \
			|| { rm -f "${tmp}"; die "${v}: futility gbb non legge la chiave root"; }
		cmp -s -n "$(stat -c %s "${O}/keys/vboot/root_key.vbpubk")" "${tmp}" "${O}/keys/vboot/root_key.vbpubk" \
			|| { rm -f "${tmp}"; die "${v}: la chiave root nel GBB non e' keys/vboot/root_key.vbpubk"; }
		rm -f "${tmp}"
		echo "  ok  ${v}: slot A e B firmati, chiave root keys/vboot/root_key.vbpubk"
	else
		echo "  ok  ${v}: slot A e B firmati con le chiavi di prova di vboot (build di prova)"
	fi
}

cmd_roms() {
	need_prepared
	local v capsule=no
	if [ "$(fw_version)" != 0x00000000 ]; then
		if [ -n "${CAPSULE_SIGNING_KEY:-}" ]; then
			capsule=yes
			command -v jcat-tool > /dev/null || die "serve jcat-tool (pacchetto jcat) per il pacchetto fwupd"
		elif [ "${RELEASE}" = yes ]; then
			die "--release ${VERSION}: senza CAPSULE_SIGNING_KEY niente capsula (docs/update.md)"
		fi
	fi
	VBOOT_KEYS_REAL=no
	if [ -n "${VBOOT_SIGNING_KEY:-}" ]; then
		install_vboot_key
		VBOOT_KEYS_REAL=yes
	elif [ "${RELEASE}" = yes ]; then
		die "--release: senza VBOOT_SIGNING_KEY gli slot non si firmano con la chiave del progetto (docs/vboot.md)"
	else
		note warning "VBOOT_SIGNING_KEY assente: slot firmati con le chiavi di prova di vboot"
		echo "  !!  VBOOT_SIGNING_KEY assente: slot firmati con le chiavi di prova di vboot (build di prova)"
	fi
	if [ "${TOOLCHAIN}" = crossgcc ]; then
		xgcc_ok || die "crossgcc mancante in ${XGCC}: prima tools/build.sh toolchain"
		# nasm e iasl del crossgcc anche per EDK2, che li cerca nel PATH
		export PATH="${XGCC}/bin:${PATH}"
	fi
	mkdir -p "${DIST}"
	local built=""
	for v in "${VARIANTS[@]}"; do
		say ".config ${v}"
		variant_config "${v}"
		say "build ${v} ($(localversion "${v}"))"
		before_build "${v}" "${built}"
		if ! mk "$(bkey "${v}")" -j"${JOBS}" ${MK_EXTRA[@]+"${MK_EXTRA[@]}"} 2>&1 | tee "${TREE}/build-$(bkey "${v}")/make.log"; then
			# con -j l'errore non e' per forza in fondo: anche le righe con "rror"
			grep -n -i -B2 -A6 'error' "${TREE}/build-$(bkey "${v}")/make.log" | tail -n 60 > "${TREE}/build-$(bkey "${v}")/errors.log" || true
			failure_report "build ${v}" "${TREE}/build-$(bkey "${v}")/errors.log" "${TREE}/build-$(bkey "${v}")/make.log"
			die "${v}: build fallita (build-$(bkey "${v}")/make.log nell'albero)"
		fi
		built="${v}"
		# i file di questa variante di un giro precedente, anche di altre versioni
		rm -f "${DIST}/${BOARD}-coreboot-"*-"${v}"[.+-]*
		collect "${v}"
		say "verifica ${v}"
		local n c chips=() args=(--board "${BOARD}" --variant "${v}" --localversion "$(localversion "${v}")"
			--cbfstool "${TREE}/build-$(bkey "${v}")/cbfstool")
		n="${DIST}/$(romname "${v}")"
		if [ -x "${TREE}/build-$(bkey "${v}")/util/cbfstool/ifittool" ]; then
			args+=(--ifittool "${TREE}/build-$(bkey "${v}")/util/cbfstool/ifittool")
		fi
		if [ "${RELEASE}" = yes ]; then args+=(--release); fi
		for c in "${BOARD_CHIPS[@]}"; do chips+=("${n}-${c%% *}-chip.rom"); done
		"${O}/tools/verify-rom.sh" "${args[@]}" "${n}.rom" "${chips[@]}" \
			|| die "${v}: la ROM non passa tools/verify-rom.sh"
		check_trusted_cert "${v}"
		check_vboot "${v}"
		check_dsdt_w3 "${v}"
		if [ "${capsule}" = yes ]; then
			say "capsula ${v} ($(fw_version))"
			make_capsule "${v}"
		fi
	done
	if [ "${capsule}" = yes ]; then
		say "metadati fwupd"
		make_fwupd_metadata
	else
		rm -f "${DIST}/${FWUPD_METADATA}" "${DIST}/${FWUPD_METADATA}.jcat"
	fi
	(cd "${DIST}" && find . -maxdepth 1 -type f \( -name '*-coreboot-*' -o -name "${FWUPD_METADATA}*" \) \
		-printf '%f\n' | LC_ALL=C sort | xargs -r sha256sum > SHA256SUMS)
	say "dist"
	ls -l "${DIST}"
}

# La build e' riproducibile? CSMWrap di nuovo da capo, confrontato con quello
# di prepare nell'albero; poi ogni variante di nuovo da capo (coreboot, EDK2
# e iPXE: la cartella di build si rifa', il workspace di EDK2 si pulisce da
# solo, iPXE lo pulisce clean_ipxe; EDK2 una volta, come in roms) e la ROM
# confrontata bit a bit con quella di roms in DIST. La data e' quella del
# commit, i PE del payload sono senza la directory di debug
# (patches/edk2/0021): con gli stessi compilatori (il crossgcc, a versioni
# fisse; gcc e binutils del sistema per EDK2, iPXE e CSMWrap) le due devono
# essere uguali. Se no, le regioni diverse e, negli slot, i file CBFS diversi.
cmd_repro() {
	need_prepared
	local v first again b bad=0
	VBOOT_KEYS_REAL=no
	if [ -n "${VBOOT_SIGNING_KEY:-}" ]; then
		install_vboot_key
		VBOOT_KEYS_REAL=yes
	fi
	# prima del crossgcc nel PATH: CSMWrap si compila con nasm del sistema
	say "seconda build di CSMWrap ${CSMWRAP_COMMIT:0:12}"
	make_csmwrap "${WORK}/csmwrap-again.efi"
	if cmp -s "${WORK}/${CSMWRAP_NAME}" "${WORK}/csmwrap-again.efi"; then
		echo "  ok  csmwrap.efi uguale a quello di prepare ($(sha256sum "${WORK}/csmwrap-again.efi" | cut -c1-16)...)"
	else
		bad=1
		echo "  NO  csmwrap.efi diverso da quello di prepare ($(stat -c%s "${WORK}/${CSMWRAP_NAME}") e $(stat -c%s "${WORK}/csmwrap-again.efi") byte)"
	fi
	rm -f "${WORK}/csmwrap-again.efi"
	if [ "${TOOLCHAIN}" = crossgcc ]; then
		xgcc_ok || die "crossgcc mancante in ${XGCC}: prima tools/build.sh toolchain"
		export PATH="${XGCC}/bin:${PATH}"
	fi
	local built=""
	for v in "${VARIANTS[@]}"; do
		first="${DIST}/$(romname "${v}").rom"
		[ -f "${first}" ] || die "repro: manca ${first}: prima tools/build.sh roms"
		b="${TREE}/build-$(bkey "${v}")"
		say "seconda build ${v} ($(localversion "${v}"))"
		variant_config "${v}"
		before_build "${v}" "${built}"
		if ! mk "$(bkey "${v}")" -j"${JOBS}" ${MK_EXTRA[@]+"${MK_EXTRA[@]}"} > "${b}/make-again.log" 2>&1; then
			grep -n -i -B2 -A6 'error' "${b}/make-again.log" | tail -n 60 > "${b}/errors.log" || true
			failure_report "seconda build ${v}" "${b}/errors.log" "${b}/make-again.log"
			die "${v}: seconda build fallita (build-$(bkey "${v}")/make-again.log nell'albero)"
		fi
		built="${v}"
		again="${b}/coreboot.rom"
		if cmp -s "${first}" "${again}"; then
			echo "  ok  ${v}: la seconda build e' uguale alla prima ($(sha256sum "${first}" | cut -c1-16)...)"
			continue
		fi
		bad=1
		echo "  NO  ${v}: la seconda build e' diversa dalla prima"
		repro_diff "${v}" "${first}" "${again}"
	done
	if [ "${bad}" != 0 ]; then
		note error "Build riproducibile" "la seconda build non e' uguale alla prima (CSMWrap, regioni e file nel log)"
		die "repro: build non riproducibile"
	fi
	echo "Build riproducibile: CSMWrap e la seconda build di ogni variante uguali alla prima." >> "${GITHUB_STEP_SUMMARY:-/dev/null}"
}

# Le regioni della mappa e, negli slot, i file CBFS in cui $2 e $3 differiscono
repro_diff() {
	local v="$1" a="$2" c="$3" cb name size off r f tmp
	cb="${TREE}/build-$(bkey "$1")/cbfstool"
	tmp="$(mktemp -d)"
	"${cb}" "${a}" layout -w 2>/dev/null | sed -n "s/^'\([A-Z_0-9]*\)' (.*size \([0-9]*\), offset \([0-9]*\))$/\1 \2 \3/p" \
		| while read -r name size off; do
			if ! cmp -s <(tail -c +$((off + 1)) "${a}" | head -c "${size}") \
				<(tail -c +$((off + 1)) "${c}" | head -c "${size}"); then
				echo "      regione ${name} diversa"
			fi
		done
	for r in COREBOOT FW_MAIN_A FW_MAIN_B; do
		"${cb}" "${a}" print -r "${r}" 2>/dev/null | awk 'NR > 2 && $1 != "" && $1 != "(empty)" { print $1 }' \
			| while read -r f; do
				# gli stage e il payload si estraggono solo con -m
				if { "${cb}" "${a}" extract -r "${r}" -n "${f}" -f "${tmp}/a" -m x86 > /dev/null 2>&1 \
						|| "${cb}" "${a}" extract -r "${r}" -n "${f}" -f "${tmp}/a" > /dev/null 2>&1; } \
					&& { "${cb}" "${c}" extract -r "${r}" -n "${f}" -f "${tmp}/c" -m x86 > /dev/null 2>&1 \
						|| "${cb}" "${c}" extract -r "${r}" -n "${f}" -f "${tmp}/c" > /dev/null 2>&1; } \
					&& ! cmp -s "${tmp}/a" "${tmp}/c"; then
					echo "      ${r}: ${f} diverso ($(stat -c%s "${tmp}/a") e $(stat -c%s "${tmp}/c") byte)"
				fi
			done
	done
	rm -rf "${tmp}"
}

# Il menu di setup della variante, dalla sua build: tools/cfr-dump.sh ne
# compila il codice sull'host (con il config.h della build) e scrive il
# record CFR che il ramstage mette nella tabella di coreboot, lo rilegge e lo
# controlla. Fuori dal menu apposta: ec_version dell'H8, che la scheda About
# della mainboard mostra come info_ec_firmware, e le opzioni di undervolting
# senza INTEL_OC_MAILBOX_ENABLE_UNDERVOLTING
cmd_menu() {
	need_prepared
	local v b
	local -a x
	for v in "${VARIANTS[@]}"; do
		b="${TREE}/build-$(bkey "${v}")"
		[ -f "${b}/config.h" ] && [ -f "${b}/build.h" ] \
			|| die "menu ${v}: ${b} non e' costruita, prima tools/build.sh roms"
		x=(-x ec_version)
		grep -q '^#define CONFIG_INTEL_OC_MAILBOX_ENABLE_UNDERVOLTING 1$' "${b}/config.h" \
			|| x+=(-x 'oc_undervolt_*')
		say "menu ${v}: il menu di setup e le sue opzioni"
		mkdir -p "${WORK}/menu-$(bkey "${v}")"
		"${O}/tools/cfr-dump.sh" -o "${WORK}/menu-$(bkey "${v}")/cfr.bin" "${x[@]}" "${TREE}" "${b}" \
			> "${WORK}/menu-$(bkey "${v}")/menu.txt" \
			|| die "menu ${v}: il menu non passa i controlli (sopra; ${WORK}/menu-$(bkey "${v}")/menu.txt)"
		tail -n 2 "${WORK}/menu-$(bkey "${v}")/menu.txt"
	done
}

# Un'applicazione UEFI di tools/efi, senza librerie: $1 il sorgente, $2 il .efi
efi_app() {
	clang --target=x86_64-unknown-windows -std=c11 -O2 -Wall -Wextra -Werror -ffreestanding \
		-fno-stack-protector -mno-red-zone -mgeneral-regs-only -nostdlib -fuse-ld=lld \
		-Wl,-subsystem:efi_application -Wl,-entry:efi_main -o "$2" "$1"
}

# Lo stesso per un driver UEFI: il boot manager avvia da una voce Driver####
# solo un'immagine con questo sottosistema
efi_driver() {
	clang --target=x86_64-unknown-windows -std=c11 -O2 -Wall -Wextra -Werror -ffreestanding \
		-fno-stack-protector -mno-red-zone -mgeneral-regs-only -nostdlib -fuse-ld=lld \
		-Wl,-subsystem:efi_boot_service_driver -Wl,-entry:efi_main -o "$2" "$1"
}

# Il passo 10 della prova di fumo: tools/efi/secure-boot-test.c compilato
# nella cartella $1 e firmato. Le chiavi nascono qui, a ogni giro: una CA di
# prova, che l'applicazione mette in db, il suo certificato figlio che la
# firma (sbsign), un altro certificato, di nessuna catena, che firma una
# copia di $2 (l'immagine da rifiutare); $2 anche senza firma; un secondo
# figlio della CA che firma un'altra copia di $2, il cui hash Authenticode
# (tools/pe-hash.py) l'applicazione mette in dbx: la firma buona non basta,
# l'immagine va rifiutata; lo stesso figlio firma $2 con un altro
# TimeDateStamp, un altro hash, da accettare. Lo shim
# firmato da Microsoft, se c'e' nel sistema (shim-signed di Debian/Ubuntu,
# o scaricabile con apt-get), e' l'immagine da accettare con le chiavi
# Microsoft di EnrollDefaultKeys; senza, quel caso resta fuori. Stampa il
# percorso dell'applicazione firmata
smoke_sb_app() {
	local d="$1" pe="$2" shim="" f
	rm -rf "${d}"
	mkdir -p "${d}"
	(
		cd "${d}" || exit 1
		openssl req -x509 -newkey rsa:2048 -sha256 -nodes -days 3650 -subj "/CN=ouroBIOS smoke CA" \
			-keyout ca.key -out ca.pem > /dev/null 2>&1 || exit 1
		openssl req -newkey rsa:2048 -sha256 -nodes -subj "/CN=ouroBIOS smoke leaf" \
			-keyout leaf.key -out leaf.csr > /dev/null 2>&1 || exit 1
		openssl x509 -req -in leaf.csr -CA ca.pem -CAkey ca.key -CAcreateserial -days 3650 -sha256 \
			-out leaf.pem > /dev/null 2>&1 || exit 1
		openssl req -x509 -newkey rsa:2048 -sha256 -nodes -days 3650 -subj "/CN=ouroBIOS smoke other" \
			-keyout other.key -out other.pem > /dev/null 2>&1 || exit 1
		openssl x509 -in ca.pem -outform DER -out cert-ca.der > /dev/null 2>&1 || exit 1
		openssl req -newkey rsa:2048 -sha256 -nodes -subj "/CN=ouroBIOS smoke leaf 2" \
			-keyout leaf2.key -out leaf2.csr > /dev/null 2>&1 || exit 1
		openssl x509 -req -in leaf2.csr -CA ca.pem -CAkey ca.key -CAcreateserial -days 3650 -sha256 \
			-out leaf2.pem > /dev/null 2>&1 || exit 1
		cp "${pe}" unsigned.efi || exit 1
		sbsign --key other.key --cert other.pem --output signed-other.efi unsigned.efi > /dev/null 2>&1 || exit 1
		# firmata da un altro figlio della CA, ma con l'hash in dbx
		sbsign --key leaf2.key --cert leaf2.pem --output signed-revoked.efi unsigned.efi > /dev/null 2>&1 || exit 1
		python3 "${O}/tools/pe-hash.py" --raw signed-revoked.efi > revoked.hash || exit 1
		[ "$(stat -c %s revoked.hash)" = 32 ] || exit 1
		# la stessa immagine con un altro TimeDateStamp (un altro hash, non in
		# dbx), firmata dallo stesso figlio: la controprova, da accettare
		python3 -I - unsigned.efi other-stamp.efi <<-'PY' || exit 1
			import struct, sys
			d = bytearray(open(sys.argv[1], "rb").read())
			pe = struct.unpack_from("<I", d, 0x3c)[0]
			struct.pack_into("<I", d, pe + 8, struct.unpack_from("<I", d, pe + 8)[0] ^ 0x5a5a5a5a)
			open(sys.argv[2], "wb").write(d)
		PY
		sbsign --key leaf2.key --cert leaf2.pem --output signed-ok.efi other-stamp.efi > /dev/null 2>&1 || exit 1
	) || { echo "  NO  smoke: le chiavi e le immagini di prova di Secure Boot (openssl, sbsign, tools/pe-hash.py) in ${d}" >&2; return 1; }
	for f in /usr/lib/shim/shimx64.efi.signed.latest /usr/lib/shim/shimx64.efi.signed /usr/share/shim-signed/shimx64.efi; do
		[ -f "${f}" ] && { shim="${f}"; break; }
	done
	if [ -z "${shim}" ] && command -v apt-get > /dev/null && command -v dpkg-deb > /dev/null; then
		mkdir -p "${d}/shim"
		if (cd "${d}/shim" && apt-get download shim-signed > /dev/null 2>&1 \
				&& dpkg-deb -x shim-signed_*.deb x > /dev/null 2>&1); then
			for f in "${d}"/shim/x/usr/lib/shim/shimx64.efi.signed.latest "${d}"/shim/x/usr/lib/shim/shimx64.efi.signed; do
				[ -f "${f}" ] && { shim="${f}"; break; }
			done
		fi
	fi
	if [ -n "${shim}" ]; then
		cp "${shim}" "${d}/shim-ms.efi" || return 1
		echo "  --  smoke: lo shim firmato da Microsoft da accettare: ${shim}" >&2
	elif [ -n "${GITHUB_ACTIONS:-}" ]; then
		# nella CI il caso ci deve essere: il runner Ubuntu ha apt-get
		echo "  NO  smoke: nessuno shim firmato da Microsoft (apt-get download shim-signed)" >&2
		return 1
	else
		: > "${d}/shim-ms.efi"
		echo "  --  smoke: nessuno shim firmato da Microsoft (shim-signed): quel caso resta fuori" >&2
	fi
	(cd "${d}" && efi_app "${O}/tools/efi/secure-boot-test.c" "${d}/sb-test.efi") \
		|| { echo "  NO  smoke: tools/efi/secure-boot-test.c non compila" >&2; return 1; }
	sbsign --key "${d}/leaf.key" --cert "${d}/leaf.pem" --output "${d}/sb-test-signed.efi" "${d}/sb-test.efi" > /dev/null 2>&1 \
		|| { echo "  NO  smoke: sbsign non firma sb-test.efi" >&2; return 1; }
	echo "${d}/sb-test-signed.efi"
}

# La prova di fumo: il payload della variante, gia' costruito da roms, in una
# ROM per QEMU q35. Del W541 non si emula niente: girano il payload (le patch
# di EDK2 e LvglPkg) e il codice comune di coreboot. DRIVERS_EFI_FW_INFO con
# il GUID e la versione della variante, come sul W541: senza, FmpDxe del
# payload non sa che firmware e' e si ferma (misconfiguration). Niente
# USE_UEFI_VARIABLE_STORE: il romstage di q35 non ha il flash scrivibile.
# Le variabili, iPXE e CSMWrap con tools/efi/setvar.c (i passi 6-8: il
# payload delle board non ha la Shell UEFI). Poi i servizi runtime spostati
# come da boot.efi di macOS
# (tools/efi/rt-reloc-test.c, il passo 9 di tools/qemu-smoke.py), l'ESRT con
# Secure Boot (tools/efi/secure-boot-test.c, il passo 10) e il TPM 1.2 di
# swtpm con il log delle misure (il passo 11): per la variante il cui
# payload e' gia' stato provato con l'altra resta solo il passo 10, con la
# sua ROM q35, perche' il GUID dell'ESRT e' nella tabella di coreboot
cmd_smoke() {
	need_prepared
	local t
	for t in qemu-system-x86_64 mformat mmd mcopy clang ld.lld openssl sbsign swtpm swtpm_setup; do
		command -v "${t}" > /dev/null \
			|| die "smoke: serve ${t} (Debian/Ubuntu: apt install qemu-system-x86 mtools clang lld openssl sbsigntool swtpm swtpm-tools)"
	done
	if [ "${TOOLCHAIN}" = crossgcc ]; then
		xgcc_ok || die "crossgcc mancante in ${XGCC}: prima tools/build.sh toolchain"
		export PATH="${XGCC}/bin:${PATH}"
	fi
	local setvar="${WORK}/setvar.efi"
	efi_app "${O}/tools/efi/setvar.c" "${setvar}" || die "smoke: tools/efi/setvar.c non compila"
	local reloc="${WORK}/rt-reloc-test.efi"
	efi_app "${O}/tools/efi/rt-reloc-test.c" "${reloc}" || die "smoke: tools/efi/rt-reloc-test.c non compila"
	local pcrs="${WORK}/tpm-pcr-test.efi"
	efi_app "${O}/tools/efi/tpm-pcr-test.c" "${pcrs}" || die "smoke: tools/efi/tpm-pcr-test.c non compila"
	local sb
	sb="$(smoke_sb_app "${WORK}/sb-test" "${reloc}")" || die "smoke: tools/efi/secure-boot-test.c"
	local v q fd guid lsv res x y tested="" tested_v="" esrt tpm2
	for v in "${VARIANTS[@]}"; do
		fd="${TREE}/build-$(bkey "${v}")/UEFIPAYLOAD.fd"
		[ -f "${fd}" ] || die "smoke ${v}: manca ${fd}, prima tools/build.sh roms"
		guid="$(sed -n 's/^CONFIG_DRIVERS_EFI_MAIN_FW_GUID="\(.*\)"$/\1/p' "$(defconfig "${v}")")"
		lsv="$(sed -n 's/^CONFIG_DRIVERS_EFI_MAIN_FW_LSV=\(.*\)$/\1/p' "$(defconfig "${v}")")"
		[ -n "${guid}" ] && [ -n "${lsv}" ] || die "smoke ${v}: GUID o LSV dell'ESRT non nel defconfig"
		tpm2=""
		if grep -qx 'CONFIG_TPM_MEASURED_BOOT_SHA1_BANK=y' "$(defconfig "${v}")"; then tpm2=--tpm2; fi
		# 1920x1080 per tutta la prova; le altre risoluzioni della board
		# (BOARD_SMOKE_SIZES: sul W541 2880x1620, il pannello 3K con
		# gfx_fb_limit) per il setup soltanto: la VGA di QEMU con 32 MiB, il
		# framebuffer e' di 18. Il setup a 2880x1620 (LvglPkg, lo stesso nei
		# due payload) una volta sola, con la prima variante
		for res in "${BOARD_SMOKE_SIZES[@]}"; do
			if [ "${res}" != 1920x1080 ] && [ "${v}" != "${VARIANTS[0]}" ]; then continue; fi
			x="${res%x*}"
			y="${res#*x}"
			q="q35-$(bkey "${v}")"
			[ "${res}" = 1920x1080 ] || q="q35-$(bkey "${v}")-${res}"
			say "smoke ${v}: coreboot per QEMU q35 a ${res} con il payload di ${v}"
			rm -rf "${TREE:?}/build-${q}"
			mkdir -p "${TREE}/build-${q}"
			{
				echo "CONFIG_VENDOR_EMULATION=y"
				echo "CONFIG_BOARD_EMULATION_QEMU_X86_Q35=y"
				echo "CONFIG_CPU_QEMU_X86_TSEG_SMM=y"
				echo "CONFIG_SMMSTORE=y"
				echo "CONFIG_PAYLOAD_ELF=y"
				echo "CONFIG_PAYLOAD_FILE=\"${fd}\""
				echo "CONFIG_GENERIC_LINEAR_FRAMEBUFFER=y"
				echo "CONFIG_DRIVERS_EMULATION_QEMU_XRES=${x}"
				echo "CONFIG_DRIVERS_EMULATION_QEMU_YRES=${y}"
				echo "CONFIG_DRIVERS_EFI_FW_INFO=y"
				echo "CONFIG_DRIVERS_EFI_MAIN_FW_GUID=\"${guid}\""
				echo "CONFIG_DRIVERS_EFI_MAIN_FW_LSV=${lsv}"
				echo "CONFIG_DRIVERS_EFI_MAIN_FW_VERSION=$(fw_version)"
				# il TPM della board (il passo 11: swtpm), con le misure di
				# coreboot: il TPM 1.2 come sul W541, o il TPM 2.0 con i
				# banchi SHA-1 e SHA-256 come sul M920x; senza il
				# dispositivo in QEMU coreboot non lo trova e va avanti
				if [ -n "${tpm2}" ]; then
					echo "CONFIG_TPM2=y"
					echo "CONFIG_TPM_MEASURED_BOOT_SHA1_BANK=y"
				else
					echo "CONFIG_TPM1=y"
				fi
				echo "CONFIG_MEMORY_MAPPED_TPM=y"
				echo "CONFIG_TPM_INIT_RAMSTAGE=y"
				echo "CONFIG_TPM_MEASURED_BOOT=y"
				# le regole dei parametri di SMMSTORE della board (patch
				# 0215): il payload deve passarli dove l'SMI di q35, con lo
				# stesso codice, li accetta
				grep -x 'CONFIG_SMMSTORE_PARAMS_IN_COM_BUFFER=y' "$(defconfig "${v}")" || true
				echo "CONFIG_LOCALVERSION=\"$(localversion "${v}")-q35\""
				if [ "${TOOLCHAIN}" = host ]; then echo "CONFIG_ANY_TOOLCHAIN=y"; fi
			} > "${TREE}/build-${q}/defconfig"
			mk "${q}" defconfig KBUILD_DEFCONFIG="build-${q}/defconfig" > "${TREE}/build-${q}/defconfig.log" 2>&1 \
				|| { cat "${TREE}/build-${q}/defconfig.log"; die "smoke ${v}: make defconfig fallito (${res})"; }
			defconfig_kept "${TREE}/build-${q}" || die "smoke ${v}: il .config di q35 non ha tutto il defconfig (${res})"
			if ! mk "${q}" -j"${JOBS}" > "${TREE}/build-${q}/make.log" 2>&1; then
				grep -n -i -B2 -A6 'error' "${TREE}/build-${q}/make.log" | tail -n 40 || true
				die "smoke ${v}: build per q35 fallita (build-${q}/make.log nell'albero)"
			fi
			say "smoke ${v}: QEMU a ${res}"
			esrt="${guid}:$(fw_version):${lsv}"
			if [ "${res}" = 1920x1080 ] && [ -n "${tested}" ] && cmp -s "${tested}" "${fd}"; then
				# lo stesso payload, byte per byte, di una variante gia'
				# provata (before_build): la prova e' la stessa, salvo il
				# GUID nella tabella di coreboot, che l'ESRT deve riportare
				echo "  ok  smoke ${v}: il payload e' quello di ${tested_v}, gia' provato a ${res}: solo il passo 10"
				python3 "${O}/tools/qemu-smoke.py" --sb-only --sb-test "${sb}" --esrt "${esrt}" \
					--out "${WORK}/smoke-$(bkey "${v}")" "${TREE}/build-${q}/coreboot.rom" \
					|| die "smoke ${v}: l'ESRT o Secure Boot non passano la prova in QEMU (${WORK}/smoke-$(bkey "${v}"))"
			elif [ "${res}" = 1920x1080 ]; then
				python3 "${O}/tools/qemu-smoke.py" --out "${WORK}/smoke-$(bkey "${v}")" --setvar "${setvar}" \
					--reloc-test "${reloc}" --sb-test "${sb}" --esrt "${esrt}" --tpm "${pcrs}" ${tpm2} \
					"${TREE}/build-${q}/coreboot.rom" \
					|| die "smoke ${v}: il payload non passa la prova in QEMU (${WORK}/smoke-$(bkey "${v}"))"
				tested="${fd}"
				tested_v="${v}"
			else
				python3 "${O}/tools/qemu-smoke.py" --setup-only --vga-mb 32 --size "${res}" \
					--out "${WORK}/smoke-$(bkey "${v}")-${res}" "${TREE}/build-${q}/coreboot.rom" \
					|| die "smoke ${v}: il setup a ${res} non passa la prova in QEMU (${WORK}/smoke-$(bkey "${v}")-${res})"
			fi
		done
	done
}

# Le righe di defconfig comuni al payload e alle ROM della prova
# dell'aggiornamento: q35, SMMSTORE come sul W541, l'ESRT e le capsule su
# disco con il GUID di prova
update_test_q35() {
	printf '%s\n' "CONFIG_VENDOR_EMULATION=y" "CONFIG_BOARD_EMULATION_QEMU_X86_Q35=y" \
		"CONFIG_CPU_QEMU_X86_TSEG_SMM=y" "CONFIG_SMMSTORE=y" "CONFIG_SMMSTORE_SIZE=0x80000" \
		"CONFIG_DRIVERS_EFI_VARIABLE_STORE=y" "CONFIG_DRIVERS_EFI_FW_INFO=y" \
		"CONFIG_DRIVERS_EFI_MAIN_FW_GUID=\"${UPDATE_TEST_GUID}\"" \
		"CONFIG_DRIVERS_EFI_MAIN_FW_LSV=${UPDATE_TEST_LSV}" \
		"CONFIG_DRIVERS_EFI_UPDATE_CAPSULES=y" "CONFIG_DRIVERS_EFI_CAPSULE_ON_DISK_SUPPORT=y"
	# i parametri di SMMSTORE solo nella pagina del com buffer, come sul W541
	# (patch 0215): le capsule e il cambio di slot passano da li'
	grep -x 'CONFIG_SMMSTORE_PARAMS_IN_COM_BUFFER=y' "${O}/configs/w541-mrc.defconfig" || true
	if [ "${TOOLCHAIN}" = host ]; then echo "CONFIG_ANY_TOOLCHAIN=y"; fi
}

# La prova dell'aggiornamento. Le ROM del W541 e le chiavi delle release non
# c'entrano: la chiave RSA delle capsule di prova nasce qui, in un sottoshell
# che la cancella quando esce, anche dopo un errore (una trap EXIT nella
# funzione prenderebbe il posto di quella di install_vboot_key). Il payload
# (EDK2 con le patch del progetto e le opzioni EDK2 del defconfig mrc, ma
# DEBUG e per q35) si costruisce in build-update-test dell'albero; le ROM di
# q35 con vboot in un worktree dell'albero con la patch di prova, che
# l'albero delle ROM non vede mai
cmd_update_test() {
	need_prepared
	local t ut ab rom
	local -a caps=()
	for t in qemu-system-x86_64 mformat mcopy mdir mmd mdel openssl clang ld.lld; do
		command -v "${t}" > /dev/null \
			|| die "update-test: serve ${t} (Debian/Ubuntu: apt install qemu-system-x86 mtools openssl clang lld)"
	done
	if [ "${TOOLCHAIN}" = crossgcc ]; then
		xgcc_ok || die "crossgcc mancante in ${XGCC}: prima tools/build.sh toolchain"
		export PATH="${XGCC}/bin:${PATH}"
	fi
	ut="${WORK}/update-test"
	ab="${WORK}/coreboot-update-test"
	rm -rf "${ut:?}"
	mkdir -p "${ut}"
	(
		trap 'rm -f "${ut}/key.pem" "${ut}/signer.pem" "${ut}/cert.cnf"' EXIT
		update_test_build "${ut}" "${ab}"
	)
	say "update-test: QEMU"
	for rom in "${UPDATE_TEST_ROMS[@]}"; do caps+=("${ut}/${rom%% *}.cap"); done
	local rc=0 last
	python3 "${O}/tools/qemu-update.py" --out "${ut}/out" --lock-test "${ut}/slot-lock-test.efi" \
		--lock-driver "${ut}/slot-lock-driver.efi" \
		--keep-cache "${ut}/B-cache.cap" --refused-store "${ut}/B-smmstore.cap" --refused-slot "${ut}/B-slot.cap" \
		"${caps[@]}" 2>&1 | tee "${ut}/qemu-update.log" || rc=$?
	if [ "${rc}" != 0 ]; then
		# nella CI il log del job non si legge sempre: l'esito di ogni passo,
		# il motivo e la fine della seriale dell'ultimo avvio in un'annotazione
		last="$(find "${ut}/out" -maxdepth 1 -name 'serial-*.log' -printf '%T@ %p\n' 2>/dev/null \
			| sort -n | tail -n 1 | cut -d' ' -f2-)"
		failure_report "update-test" "${ut}/qemu-update.log" ${last:+"${last}"}
		die "update-test: l'aggiornamento non passa la prova in QEMU (${ut}/out)"
	fi
}

# La chiave di prova, il payload, le ROM A, B, C e D e le loro capsule in $1,
# con B-cache.cap (B senza RW_MRC_CACHE nel manifest) e due capsule di B che
# il payload rifiuta (patch edk2/0045): B-smmstore.cap, con SMMSTORE oltre ai
# due slot, e B-slot.cap, con il solo RW_SECTION_A; il worktree in $2. Il
# nome di ogni ROM ha versione e variante, come quello delle release: il
# setup le legge dallo slot (patch edk2/0020)
update_test_build() {
	local ut="$1" ab="$2" b d fd rom n ver
	say "update-test: la chiave delle capsule di prova"
	(
		umask 077
		printf '%s\n' '[req]' 'distinguished_name = dn' 'x509_extensions = ext' 'prompt = no' \
			'[dn]' 'O = ouroBIOS' 'CN = ouroBIOS update test in QEMU (not a release key)' '[ext]' \
			'basicConstraints = critical,CA:FALSE' 'keyUsage = critical,digitalSignature' \
			'subjectKeyIdentifier = hash' > "${ut}/cert.cnf"
		openssl req -x509 -new -newkey rsa:2048 -sha256 -days 1 -nodes -config "${ut}/cert.cnf" \
			-keyout "${ut}/key.pem" -out "${ut}/cert.pem" 2> /dev/null
	) || die "update-test: openssl req fallito"

	say "update-test: payload EDK2 DEBUG per q35, che si fida della chiave di prova"
	b="${TREE}/build-update-test"
	rm -rf "${b:?}"
	mkdir -p "${b}"
	{
		update_test_q35
		echo "CONFIG_DRIVERS_EFI_MAIN_FW_VERSION=${UPDATE_TEST_LSV}"
		echo "CONFIG_OPTION_BACKEND_NONE=y"
		echo "CONFIG_PAYLOAD_EDK2=y"
		# le opzioni EDK2 del W541, senza iPXE e CSMWrap: la prova non li usa
		# e la FD di una build DEBUG (12 MiB, patch edk2/0024) tiene cosi'
		# circa 1 MiB di margine
		grep -E '^CONFIG_EDK2_' "${O}/configs/w541-mrc.defconfig" | grep -Ev 'IPXE|CSMWRAP' || true
		echo "CONFIG_EDK2_DEBUG=y"
		# il setup grafico del W541 (LvglPkg): con la seriale sarebbe di testo
		echo "CONFIG_EDK2_USE_LVGL_RENDERER=y"
		echo "CONFIG_DRIVERS_EFI_CAPSULE_TRUSTED_PUBLIC_CERT=\"${ut}/cert.pem\""
		echo "CONFIG_LOCALVERSION=\"ouroBIOS-update-test-payload\""
	} > "${b}/defconfig"
	mk update-test defconfig KBUILD_DEFCONFIG="build-update-test/defconfig" > "${b}/defconfig.log" 2>&1 \
		|| { cat "${b}/defconfig.log"; die "update-test: make defconfig del payload fallito"; }
	defconfig_kept "${b}" || die "update-test: il .config del payload non ha tutto il defconfig"
	if ! mk update-test -j"${JOBS}" > "${b}/make.log" 2>&1; then
		failure_report "update-test: payload" "${b}/make.log"
		grep -n -i -B2 -A6 'error' "${b}/make.log" | tail -n 40 || true
		die "update-test: build del payload fallita (build-update-test/make.log nell'albero)"
	fi
	fd="${b}/UEFIPAYLOAD.fd"
	[ -f "${fd}" ] || die "update-test: la build non ha fatto ${fd}"

	say "update-test: worktree dell'albero con ${UPDATE_TEST_PATCH}"
	git -C "${TREE}" worktree remove --force "${ab}" > /dev/null 2>&1 || true
	rm -rf "${ab:?}"
	git -C "${TREE}" worktree prune
	git -C "${TREE}" worktree add -q --detach "${ab}" HEAD || die "update-test: git worktree add fallito"
	git -C "${ab}" apply "${O}/${UPDATE_TEST_PATCH}" || die "update-test: ${UPDATE_TEST_PATCH} non applica"
	# vboot, l'unico submodule che serve a q35, e il crossgcc: quelli dell'albero
	{ rmdir "${ab}/3rdparty/vboot" && ln -s "${TREE}/3rdparty/vboot" "${ab}/3rdparty/vboot"; } \
		|| die "update-test: 3rdparty/vboot nel worktree"
	if [ "${TOOLCHAIN}" = crossgcc ]; then ln -s "${XGCC}" "${ab}/util/crossgcc/xgcc"; fi

	local -a pids=()
	local i
	for rom in "${UPDATE_TEST_ROMS[@]}"; do
		read -r n ver <<< "${rom}"
		say "update-test: ROM ${n} per q35 con vboot A/B, versione ${ver}"
		d="${ab}/build-${n}"
		mkdir -p "${d}"
		{
			update_test_q35
			echo "CONFIG_DRIVERS_EFI_MAIN_FW_VERSION=${ver}"
			echo "CONFIG_VBOOT=y"
			echo "CONFIG_VBOOT_SLOTS_RW_AB=y"
			echo "CONFIG_VBOOT_MOCK_SECDATA=y"
			# il measured boot del M920x: verstage avvia il TPM 2.0 (swtpm in
			# tools/qemu-update.py, i banchi SHA-1 e SHA-256) e misura in
			# tutti e due; l'ultimo avvio della prova e' senza TPM (patch 0199)
			echo "CONFIG_TPM2=y"
			echo "CONFIG_MEMORY_MAPPED_TPM=y"
			echo "CONFIG_TPM_MEASURED_BOOT=y"
			echo "CONFIG_TPM_MEASURED_BOOT_SHA1_BANK=y"
			echo "CONFIG_FMDFILE=\"src/mainboard/emulation/qemu-q35/update-test.fmd\""
			echo "CONFIG_PAYLOAD_ELF=y"
			echo "CONFIG_PAYLOAD_FILE=\"${fd}\""
			echo "CONFIG_DEBUG_SMI=y"
			printf 'CONFIG_LOCALVERSION="ouroBIOS-%s-mrc+update-test-%s"\n' "$(fw_tag "${ver}")" "${n}"
			if [ "${n}" = "${UPDATE_TEST_SCREEN}" ]; then
				echo "CONFIG_GENERIC_LINEAR_FRAMEBUFFER=y"
				echo "CONFIG_DRIVERS_EMULATION_QEMU_XRES=1920"
				echo "CONFIG_DRIVERS_EMULATION_QEMU_YRES=1080"
			fi
		} > "${d}/defconfig"
		mk_in "${ab}" "${n}" defconfig KBUILD_DEFCONFIG="build-${n}/defconfig" > "${d}/defconfig.log" 2>&1 \
			|| { cat "${d}/defconfig.log"; die "update-test: make defconfig della ROM ${n} fallito"; }
		defconfig_kept "${d}" || die "update-test: il .config della ROM ${n} non ha tutto il defconfig"
		# le quattro ROM insieme: ogni build sta nella sua build-${n} e
		# una build di coreboot ha tratti a un solo processo
		mk_in "${ab}" "${n}" -j"${JOBS}" > "${d}/make.log" 2>&1 &
		pids+=("$!")
	done
	for i in "${!pids[@]}"; do
		read -r n ver <<< "${UPDATE_TEST_ROMS[i]}"
		d="${ab}/build-${n}"
		if ! wait "${pids[i]}"; then
			kill "${pids[@]}" 2> /dev/null || true
			wait || true
			failure_report "update-test: ROM ${n}" "${d}/make.log"
			grep -n -i -B2 -A6 'error' "${d}/make.log" | tail -n 40 || true
			die "update-test: build della ROM ${n} fallita (${d}/make.log)"
		fi
	done

	say "update-test: l'applicazione UEFI che prova il blocco dell'altro slot"
	efi_app "${O}/tools/efi/slot-lock-test.c" "${ut}/slot-lock-test.efi" \
		|| die "update-test: tools/efi/slot-lock-test.c non compila"
	# la voce Driver0000 della prova: codice non del firmware prima di ogni
	# voce di boot (edk2/0068)
	efi_driver "${O}/tools/efi/slot-lock-driver.c" "${ut}/slot-lock-driver.efi" \
		|| die "update-test: tools/efi/slot-lock-driver.c non compila"

	say "update-test: capsule A, B, C e D, firmate con la chiave di prova"
	(umask 077; cat "${ut}/key.pem" "${ut}/cert.pem" > "${ut}/signer.pem") || die "update-test: signer.pem"
	for rom in "${UPDATE_TEST_ROMS[@]}"; do
		read -r n ver <<< "${rom}"
		generate_capsule "${ab}/build-${n}/coreboot.rom" "${ut}/${n}.cap" "${UPDATE_TEST_GUID}" "${ver}" \
			"${UPDATE_TEST_LSV}" "${ut}/signer.pem" "${ut}/cert.pem" "${CAPSULE_REGIONS[@]}" \
			|| die "update-test: capsula ${n} non fatta"
	done
	# la capsula di B con i soli due slot, come BOARD_CAPSULE_REGIONS del
	# M920x: il payload non deve toccare RW_MRC_CACHE
	read -r n ver <<< "${UPDATE_TEST_ROMS[1]}"
	generate_capsule "${ab}/build-${n}/coreboot.rom" "${ut}/${n}-cache.cap" "${UPDATE_TEST_GUID}" "${ver}" \
		"${UPDATE_TEST_LSV}" "${ut}/signer.pem" "${ut}/cert.pem" RW_SECTION_A RW_SECTION_B \
		|| die "update-test: capsula ${n}-cache non fatta"
	# firmate come le altre, ma il payload non le scrive: una regione che un
	# aggiornamento non scrive (PcdFmpDeviceSmmAllowedRegions), uno slot solo
	generate_capsule "${ab}/build-${n}/coreboot.rom" "${ut}/${n}-smmstore.cap" "${UPDATE_TEST_GUID}" "${ver}" \
		"${UPDATE_TEST_LSV}" "${ut}/signer.pem" "${ut}/cert.pem" RW_SECTION_A RW_SECTION_B SMMSTORE \
		|| die "update-test: capsula ${n}-smmstore non fatta"
	generate_capsule "${ab}/build-${n}/coreboot.rom" "${ut}/${n}-slot.cap" "${UPDATE_TEST_GUID}" "${ver}" \
		"${UPDATE_TEST_LSV}" "${ut}/signer.pem" "${ut}/cert.pem" RW_SECTION_A \
		|| die "update-test: capsula ${n}-slot non fatta"
}

# Le prove unitarie del payload sull'host: la piattaforma di prova
# UefiPayloadPkgHostTest (OuroBiosPkg/Test nel package, UefiPayloadPkg/Test
# nell'albero di MrChromebox), compilata come la fa
# UnitTestFrameworkPkgHost.dsc.inc (NOOPT, gcc del sistema, AddressSanitizer)
# nell'albero di EDK2 delle ROM (EDK2_DIR, con il package accanto), con i
# submodule che servono solo alle prove: cmocka, e quelli che i .dec di
# UnitTestFrameworkPkg, MdePkg e MdeModulePkg nominano tra gli include. Build
# e Conf in WORK/edk2-unit-test, fuori dal workspace del Makefile di
# coreboot; ogni prova, e il suo esito, in un log li'
EDK2_UNIT_TEST_SUBMODULES=(UnitTestFrameworkPkg/Library/CmockaLib/cmocka
	UnitTestFrameworkPkg/Library/GoogleTestLib/googletest UnitTestFrameworkPkg/Library/SubhookLib/subhook
	MdePkg/Library/MipiSysTLib/mipisyst MdeModulePkg/Library/BrotliCustomDecompressLib/brotli)
cmd_edk2_unit_test() {
	need_prepared
	local ws="${WORK}/edk2-unit-test" dsc pkgs="" p t name n=0
	local -a bad=()
	if [ "$(edk2_base)" = package ]; then
		dsc="OuroBiosPkg/Test/UefiPayloadPkgHostTest.dsc"
		pkgs=":${TREE}/${EDK2_PACKAGES_SUBDIR}"
	else
		dsc="UefiPayloadPkg/Test/UefiPayloadPkgHostTest.dsc"
	fi
	say "edk2-unit-test: ${dsc}"
	rm -rf "${ws:?}"
	mkdir -p "${ws}"
	# prepare ha messo nei submodule lasciati fuori le cartelle di include
	# dei .dec, vuote (edk2_dec_includes): via, perche' il clone le vuole vuote
	for p in "${EDK2_UNIT_TEST_SUBMODULES[@]}"; do
		[ ! -e "${EDK2_DIR}/${p}/.git" ] && [ -d "${EDK2_DIR}/${p}" ] || continue
		[ -z "$(find "${EDK2_DIR}/${p}" -type f -print -quit)" ] \
			|| die "edk2-unit-test: ${p} non e' un submodule inizializzato e ha dei file"
		rm -rf "${EDK2_DIR:?}/${p}"
	done
	git -C "${EDK2_DIR}" submodule update -q --init --force --filter=blob:none -- "${EDK2_UNIT_TEST_SUBMODULES[@]}" \
		|| die "edk2-unit-test: i submodule delle prove non arrivano (${EDK2_UNIT_TEST_SUBMODULES[*]})"
	if ! make -C "${EDK2_DIR}/BaseTools/Source/C" -j"${JOBS}" > "${ws}/basetools.log" 2>&1; then
		failure_report "edk2-unit-test: BaseTools" "${ws}/basetools.log"
		die "edk2-unit-test: BaseTools non compila (${ws}/basetools.log)"
	fi
	# edksetup.sh e build di EDK2 non sono fatti per set -eu
	if ! (
		set +eu
		export WORKSPACE="${ws}" PACKAGES_PATH="${EDK2_DIR}${pkgs}" PYTHON_COMMAND=python3
		unset CC
		cd "${ws}" || exit 1
		# shellcheck source=/dev/null
		source "${EDK2_DIR}/edksetup.sh" > /dev/null || exit 1
		build -p "${dsc}" -a X64 -t GCC -b NOOPT -n "${JOBS}"
	) > "${ws}/build.log" 2>&1; then
		failure_report "edk2-unit-test: build" "${ws}/build.log"
		die "edk2-unit-test: le prove non compilano (${ws}/build.log)"
	fi
	for t in "${ws}"/Build/UefiPayloadPkg/HostTest/NOOPT_GCC/X64/*Test; do
		[ -f "${t}" ] && [ -x "${t}" ] || continue
		name="$(basename "${t}")"
		n=$((n + 1))
		if "${t}" > "${ws}/${name}.log" 2>&1; then
			echo "  ok  ${name}: $(grep -o '[0-9]* test(s) run' "${ws}/${name}.log" | tail -n 1 | cut -d' ' -f1) prove passate"
		else
			grep -E '^\[  (FAILED|ERROR) ' "${ws}/${name}.log" | sed "s/^/  NO  ${name}: /" || true
			failure_report "edk2-unit-test: ${name}" "${ws}/${name}.log"
			bad+=("${name}")
		fi
	done
	[ "${n}" -gt 0 ] || die "edk2-unit-test: nessuna prova in ${ws}/Build/UefiPayloadPkg/HostTest"
	[ ${#bad[@]} -eq 0 ] || die "edk2-unit-test: non passano ${bad[*]} (${ws})"
}

# L'EDK2 di TianoCore al commit di EDK2_UPSTREAM_TAG, con i suoi soli
# submodule della lista e nessuna patch (la prima fase: com'e')
prepare_edk2_upstream() {
	local d="${TREE}/${EDK2_UPSTREAM_SUBDIR}" p got old
	say "EDK2 di TianoCore ${EDK2_UPSTREAM_TAG} (${EDK2_UPSTREAM_COMMIT:0:12})"
	if [ ! -d "${d}/.git" ]; then
		rm -rf "${d}"
		mkdir -p "$(dirname "${d}")"
		git clone -q --filter=blob:none --no-checkout "${EDK2_UPSTREAM_REPO}" "${d}" \
			|| die "EDK2 di TianoCore: clone da ${EDK2_UPSTREAM_REPO} fallito"
	fi
	git -C "${d}" fetch -q origin "refs/tags/${EDK2_UPSTREAM_TAG}:refs/tags/${EDK2_UPSTREAM_TAG}" \
		|| die "EDK2 di TianoCore: il tag ${EDK2_UPSTREAM_TAG} non arriva"
	got="$(git -C "${d}" rev-parse "${EDK2_UPSTREAM_TAG}^{commit}")"
	[ "${got}" = "${EDK2_UPSTREAM_COMMIT}" ] \
		|| die "EDK2 di TianoCore: ${EDK2_UPSTREAM_TAG} e' ${got:0:12}, non ${EDK2_UPSTREAM_COMMIT:0:12} (EDK2_UPSTREAM_COMMIT)"
	old="$(git -C "${d}" rev-parse -q --verify 'HEAD^{commit}' 2> /dev/null || true)"
	git -C "${d}" checkout -q --force --detach "${EDK2_UPSTREAM_COMMIT}"
	git -C "${d}" clean -q -fd
	edk2_basetools_clean "${d}" "${old}" "${EDK2_UPSTREAM_COMMIT}"
	git -C "${d}" config --unset-all submodule.active 2>/dev/null || true
	for p in $(git -C "${d}" config --name-only --get-regexp '^submodule\..*\.active$' 2>/dev/null); do
		git -C "${d}" config --unset-all "${p}"
	done
	for p in "${EDK2_UPSTREAM_SUBMODULES[@]}"; do
		git -C "${d}" config --add submodule.active "${p}"
		[ -e "${d}/${p}/.git" ] || rm -rf "${d:?}/${p}"
	done
	git -C "${d}" submodule update -q --init --force --filter=blob:none "${EDK2_UPSTREAM_SUBMODULES[@]}" \
		|| die "EDK2 di TianoCore: submodule"
	git -C "${d}/CryptoPkg/Library/OpensslLib/openssl" config submodule.active "__none__"
	git -C "${d}" submodule foreach -q --recursive 'git clean -q -fd'
	edk2_dec_includes "${d}" "${EDK2_UPSTREAM_SUBMODULES[@]}"
	echo "  submodule: ${EDK2_UPSTREAM_SUBMODULES[*]}"
}

# La prima fase del passaggio a EDK II di TianoCore (docs/roadmap.md): il
# payload di EDK2_UPSTREAM_TAG com'e', costruito dal Makefile di coreboot
# (EDK2_REPO_OFFICIAL) in una ROM per QEMU q35 con il coreboot di questo
# albero, SMMSTORE e il TPM 1.2 come sul W541, poi tools/qemu-smoke.py
# --upstream: la Shell con le variabili in SMMSTORE, i servizi runtime
# spostati come da boot.efi di macOS, le misure nel log del TPM. Dice cosa
# manca prima del setup, di Secure Boot e delle capsule. Mai in una release:
# build in build-q35-tianocore dell'albero, esito in WORK/edk2-upstream
# Il package del progetto per EDK II di TianoCore (docs/edk2-migration.md,
# fasi (b) e (c)) in EDK2_PACKAGES_SUBDIR dell'albero, la cartella di
# CONFIG_EDK2_PACKAGES_PATH (patch 0216): edk2/OuroBiosPkg, dove ogni
# OuroBiosPkg.<ext>.patch e' applicata a UefiPayloadPkg.<ext> dell'albero di
# TianoCore e da' OuroBiosPkg.<ext> (il .dsc e l'.fdf: una patch che non
# applica piu' a un tag nuovo si ferma qui); accanto LvglPkg al suo commit
# con patches/lvglpkg, come il submodule dell'EDK2 di MrChromebox in
# prepare_edk2, e i font della schermata di aggiornamento dai suoi
# (tools/ui-font.py)
edk2_package() {
	local tiano="${TREE}/${EDK2_UPSTREAM_SUBDIR}" dst="${TREE}/${EDK2_PACKAGES_SUBDIR}" p e n=0
	local lv="${TREE}/${EDK2_PACKAGES_SUBDIR}/LvglPkg"
	mkdir -p "${dst}"
	rm -rf "${dst:?}/OuroBiosPkg"
	cp -r "${O}/edk2/OuroBiosPkg" "${dst}/"
	for p in "${dst}"/OuroBiosPkg/OuroBiosPkg.*.patch; do
		[ -e "${p}" ] || continue
		e="${p%.patch}"
		e="${e##*.}"
		cp "${tiano}/UefiPayloadPkg/UefiPayloadPkg.${e}" "${dst}/OuroBiosPkg/OuroBiosPkg.${e}"
		(cd "${dst}/OuroBiosPkg" && git apply -p1 "${p}") \
			|| die "edk2: ${p##*/} non applica a UefiPayloadPkg.${e} di ${EDK2_UPSTREAM_TAG}"
		rm -f "${p}"
	done
	# LvglPkg, un clone parziale come l'EDK2 di MrChromebox, dal mirror del
	# progetto se il suo repository non ha piu' il commit (pinned_commit)
	if [ ! -d "${lv}/.git" ]; then
		rm -rf "${lv}"
		git clone -q --filter=blob:none --no-checkout "${LVGLPKG_REPO}" "${lv}" || {
			rm -rf "${lv}"
			git clone -q --filter=blob:none --no-checkout "${LVGLPKG_MIRROR}" "${lv}"
		} || die "LvglPkg: clone da ${LVGLPKG_REPO} e da ${LVGLPKG_MIRROR} fallito"
	fi
	pinned_commit "${lv}" "${LVGLPKG_COMMIT}" "${LVGLPKG_MIRROR}" \
		|| die "LvglPkg: ${LVGLPKG_COMMIT:0:12} non c'e' ne' in ${LVGLPKG_REPO} ne' in ${LVGLPKG_MIRROR}"
	git -C "${lv}" checkout -q --force --detach "${LVGLPKG_COMMIT}" || die "LvglPkg: ${LVGLPKG_COMMIT:0:12}"
	git -C "${lv}" clean -q -fd
	git -C "${lv}" submodule update -q --init --force --filter=blob:none || die "LvglPkg: il submodule di LVGL"
	lvgl_pin "${lv}"
	git -C "${lv}" submodule foreach -q --recursive 'git clean -q -fd'
	while read -r p; do
		[ -f "${O}/patches/lvglpkg/${p}" ] || die "patches/lvglpkg/series: ${p} non c'e'"
		git -C "${lv}" apply --whitespace=nowarn "${O}/patches/lvglpkg/${p}" \
			|| die "patches/lvglpkg/${p} non applica su LvglPkg ${LVGLPKG_COMMIT:0:12}"
		n=$((n + 1))
	done < <(series lvglpkg)
	python3 "${O}/tools/ui-font.py" "${lv}/Library/LvglLib/lvgl/src/font" \
		"${dst}/OuroBiosPkg/Library/UpdateScreenLib/UpdateScreenFont.c" \
		|| die "tools/ui-font.py: i font della schermata di aggiornamento del package non si fanno"
	echo "  edk2/OuroBiosPkg e LvglPkg ${LVGLPKG_COMMIT:0:12} (LVGL ${LVGL_DESCRIBE}) con ${n} patch di patches/lvglpkg in ${EDK2_PACKAGES_SUBDIR}"
}

# Le patch portate (patches/tianocore/series, la fase (c)) sull'albero di
# TianoCore, per la ROM del package soltanto: dopo le ROM di EDK2_UPSTREAM_TAG
# com'e'. Con i file modificati il Makefile di coreboot non lo riporta al
# commit ("Working directory not clean; will not overwrite"), come l'EDK2 di
# MrChromebox con patches/edk2; prepare_edk2_upstream lo rimette com'era
edk2_upstream_carry() {
	local d="${TREE}/${EDK2_UPSTREAM_SUBDIR}" p n=0
	while read -r p; do
		[ -f "${O}/patches/tianocore/${p}" ] || die "patches/tianocore/series: ${p} non c'e'"
		git -C "${d}" apply --whitespace=nowarn "${O}/patches/tianocore/${p}" \
			|| die "patches/tianocore/${p} non applica su ${EDK2_UPSTREAM_TAG}"
		n=$((n + 1))
	done < <(series tianocore)
	echo "  ${n} patch di patches/tianocore/series su ${EDK2_UPSTREAM_TAG}"
}

# Una ROM per QEMU q35 con il payload di EDK2_UPSTREAM_TAG in build-$1
# dell'albero; le altre righe ($2...) vanno nel suo defconfig. Torna 1 se
# la build non riesce (il resto di edk2-upstream va avanti)
edk2_upstream_rom() {
	local q="$1" b="${TREE}/build-$1" l
	shift
	rm -rf "${b:?}"
	mkdir -p "${b}"
	{
		echo "CONFIG_VENDOR_EMULATION=y"
		echo "CONFIG_BOARD_EMULATION_QEMU_X86_Q35=y"
		echo "CONFIG_CPU_QEMU_X86_TSEG_SMM=y"
		echo "CONFIG_SMMSTORE=y"
		echo "CONFIG_PAYLOAD_EDK2=y"
		# TianoCore com'e', se le righe in piu' non dicono un altro
		# repository (il package, EDK2_PACKAGE_CONFIG)
		if ! printf '%s\n' "$@" | grep -q '^CONFIG_EDK2_REPO_'; then
			echo "CONFIG_EDK2_REPO_OFFICIAL=y"
			echo "CONFIG_EDK2_TAG_OR_REV=\"${EDK2_UPSTREAM_COMMIT}\""
		fi
		# il payload DEBUG: i suoi messaggi (variabili, FTW, FVB, TPM) sulla
		# seriale, che qemu-smoke.py --upstream riporta di un passo fallito
		echo "CONFIG_EDK2_DEBUG=y"
		echo "CONFIG_GENERIC_LINEAR_FRAMEBUFFER=y"
		echo "CONFIG_DRIVERS_EMULATION_QEMU_XRES=1920"
		echo "CONFIG_DRIVERS_EMULATION_QEMU_YRES=1080"
		echo "CONFIG_TPM1=y"
		echo "CONFIG_MEMORY_MAPPED_TPM=y"
		echo "CONFIG_TPM_INIT_RAMSTAGE=y"
		echo "CONFIG_TPM_MEASURED_BOOT=y"
		echo "CONFIG_LOCALVERSION=\"ouroBIOS-${VERSION}-tianocore-q35\""
		if [ "${TOOLCHAIN}" = host ]; then echo "CONFIG_ANY_TOOLCHAIN=y"; fi
		for l in "$@"; do echo "${l}"; done
	} > "${b}/defconfig"
	mk "${q}" defconfig KBUILD_DEFCONFIG="build-${q}/defconfig" > "${b}/defconfig.log" 2>&1 \
		|| { cat "${b}/defconfig.log"; die "edk2-upstream: make defconfig di ${q} fallito"; }
	defconfig_kept "${b}" || die "edk2-upstream: il .config di ${q} non ha tutto il defconfig"
	if ! mk "${q}" -j"${JOBS}" > "${b}/make.log" 2>&1; then
		# gli errori di EDK II (build.py, GenFds, GenFv e gli altri tool, il
		# compilatore) e di make, senza le righe che dicono solo -Werror
		grep -n -E '(error|ERROR|Error) ?[0-9]{3,}|Gen(Fds|Fv|Ffs|Sec)|: error:|exceed|\] Error [0-9]' \
			"${b}/make.log" | grep -v -e '-Werror' | tail -n 60 > "${b}/errors.log" || true
		failure_report "edk2-upstream: build di ${q}" "${b}/errors.log" "${b}/make.log"
		return 1
	fi
	# le opzioni con cui il Makefile di coreboot ha costruito il payload, e
	# quanto occupa nella ROM
	sed -n '/##### edk2 Build Summary #####/,/Toolchain:/p' "${b}/make.log" | head -n 60 || true
	"${b}/cbfstool" "${b}/coreboot.rom" print -r COREBOOT | grep -E '^(Name|fallback/payload|\(empty\))' || true
}

cmd_edk2_upstream() {
	need_prepared
	local t q b sb pkg reloc pcrs g
	local gaps=() bad=()
	for t in qemu-system-x86_64 mformat mmd mcopy clang ld.lld swtpm; do
		command -v "${t}" > /dev/null \
			|| die "edk2-upstream: serve ${t} (Debian/Ubuntu: apt install qemu-system-x86 mtools clang lld swtpm)"
	done
	if [ "${TOOLCHAIN}" = crossgcc ]; then
		xgcc_ok || die "crossgcc mancante in ${XGCC}: prima tools/build.sh toolchain"
		export PATH="${XGCC}/bin:${PATH}"
	fi
	# Con i defconfig sul package l'albero di TianoCore e' anche quello delle
	# ROM: qui torna al tag senza patch per le prime due immagini, poi ha di
	# nuovo patches/tianocore e il package per la terza. Fino ad allora
	# l'albero non e' quello di prepare: senza il suo stato un'altra fase si
	# ferma (need_prepared), anche se questa si ferma prima
	if [ "$(edk2_base)" = package ]; then rm -f "${STAMP}"; fi
	prepare_edk2_upstream
	q="q35-tianocore"
	b="${TREE}/build-${q}"
	say "edk2-upstream: coreboot per QEMU q35 con il payload di ${EDK2_UPSTREAM_TAG}"
	edk2_upstream_rom "${q}" "CONFIG_EDK2_CUSTOM_BUILD_PARAMS=\"${EDK2_UPSTREAM_TIMER}\"" \
		|| die "edk2-upstream: build per q35 fallita (build-${q}/make.log nell'albero)"
	# la stessa ROM con Secure Boot (AuthVariableLib, SecureBootConfigDxe):
	# il Kconfig di coreboot non da' EDK2_SECURE_BOOT_SUPPORT con
	# EDK2_REPO_OFFICIAL, il .dsc di UefiPayloadPkg ha SECURE_BOOT_ENABLE.
	# Con l'FD di 7 MiB di UefiPayloadPkg.fdf GenFv non ha fatto PLDFV (run
	# di c8609ee): 12 MiB, come il payload DEBUG del progetto (edk2/0024);
	# un -D della riga di comando vince sul DEFINE dell'.fdf (FdfParser.py,
	# _GetMacroValue), senza patch
	sb="${TREE}/build-${q}-sb"
	say "edk2-upstream: la stessa con SECURE_BOOT_ENABLE"
	if ! edk2_upstream_rom "${q}-sb" \
		"CONFIG_EDK2_CUSTOM_BUILD_PARAMS=\"-D SECURE_BOOT_ENABLE=TRUE -D FD_SIZE=0x00C00000 -D NUM_BLOCKS=0xC00 ${EDK2_UPSTREAM_TIMER}\""; then
		bad+=("la build con SECURE_BOOT_ENABLE (build-${q}-sb/make.log nell'albero)")
		sb=""
	fi
	# e una terza dal package del progetto fuori dall'albero (edk2/OuroBiosPkg
	# e LvglPkg, le fasi (b) e (c)), sull'albero con patches/tianocore: i
	# moduli e la piattaforma del payload delle ROM, con le loro opzioni
	# (EDK2_PACKAGE_CONFIG, Secure Boot compreso)
	pkg="${TREE}/build-${q}-pkg"
	say "edk2-upstream: la stessa da edk2/OuroBiosPkg, fuori dall'albero di EDK II"
	edk2_upstream_carry
	edk2_package
	if [ "$(edk2_base)" = package ]; then state > "${STAMP}"; fi
	# con SMMSTORE_PARAMS_IN_COM_BUFFER come le board (patch 0215, la WSMT):
	# gli argomenti di SMMSTORE solo nella pagina del com buffer (edk2/0044);
	# senza i driver che le board lasciano fuori, con il loro log del TPM
	# (edk2_params): l'FD DEBUG di 12 MiB (edk2/0024) basta come per il
	# payload di update-test
	if ! edk2_upstream_rom "${q}-pkg" "${EDK2_PACKAGE_CONFIG[@]}" "CONFIG_SMMSTORE_PARAMS_IN_COM_BUFFER=y" \
		"CONFIG_EDK2_CUSTOM_BUILD_PARAMS=\"$(sed -n 's/^CONFIG_EDK2_CUSTOM_BUILD_PARAMS="\(.*\)"$/\1/p' \
			"${O}/configs/w541-mrc.defconfig") --pcd gEfiSecurityPkgTokenSpaceGuid.PcdTcgLogAreaMinLen=0x40000\""; then
		bad+=("la build da edk2/OuroBiosPkg (build-${q}-pkg/make.log nell'albero)")
		pkg=""
	fi
	reloc="${WORK}/rt-reloc-test.efi"
	efi_app "${O}/tools/efi/rt-reloc-test.c" "${reloc}" || die "edk2-upstream: tools/efi/rt-reloc-test.c non compila"
	pcrs="${WORK}/tpm-pcr-test.efi"
	efi_app "${O}/tools/efi/tpm-pcr-test.c" "${pcrs}" || die "edk2-upstream: tools/efi/tpm-pcr-test.c non compila"
	for g in "${EDK2_UPSTREAM_GAPS[@]}"; do
		# senza la ROM con Secure Boot il suo passo non c'e'
		[ -n "${sb}" ] || [ "${g%%:*}" != "variabili autenticate" ] || continue
		gaps+=(--gap "${g}")
	done
	say "edk2-upstream: QEMU"
	python3 "${O}/tools/qemu-smoke.py" --upstream --out "${WORK}/edk2-upstream" --reloc-test "${reloc}" \
		--tpm "${pcrs}" ${sb:+--auth-rom "${sb}/coreboot.rom"} "${gaps[@]}" "${b}/coreboot.rom" \
		|| bad+=("qualche passo non passa con ${EDK2_UPSTREAM_TAG} (${WORK}/edk2-upstream)")
	if [ -n "${pkg}" ]; then
		# gli stessi passi, le lacune del package; con Secure Boot nel
		# package anche quelli delle variabili autenticate, sulla stessa ROM
		gaps=()
		for g in "${EDK2_PACKAGE_GAPS[@]}"; do gaps+=(--gap "${g}"); done
		say "edk2-upstream: QEMU con edk2/OuroBiosPkg"
		python3 "${O}/tools/qemu-smoke.py" --upstream --out "${WORK}/edk2-upstream/pkg" --reloc-test "${reloc}" \
			--tpm "${pcrs}" --auth-rom "${pkg}/coreboot.rom" "${gaps[@]}" "${pkg}/coreboot.rom" \
			|| bad+=("qualche passo non passa con edk2/OuroBiosPkg (${WORK}/edk2-upstream/pkg)")
	fi
	if [ ${#bad[@]} -ne 0 ]; then
		for g in "${bad[@]}"; do echo "  NO  ${g}"; done
		die "edk2-upstream: ${bad[0]}$([ ${#bad[@]} -eq 1 ] || echo " (e altro: sopra)")"
	fi
}

# Il package e l'EDK2 di MrChromebox (docs/edk2-migration.md, fase (d)): la
# prima variante della board con l'EDK2 dei defconfig, quello delle ROM, in
# build-<variante> dell'albero, e la stessa con l'altro, in
# build-<variante>-tianocore (EDK2_PACKAGE_CONFIG al posto del commit di
# MrChromebox) o build-<variante>-mrchromebox (EDK2_MRCHROMEBOX_COMMIT al
# posto di EDK2_PACKAGE_CONFIG), con il resto del defconfig uguale. Le
# opzioni EDK2 dei due .config devono essere le stesse e i due
# UEFIPAYLOAD.fd uguali byte per byte; se no tools/fv-diff.py dice i file
# FFS diversi e, dei moduli, le sezioni (la variante va in EDK2_PARITY_BAD).
# Con le chiavi di prova di vboot, che il payload non contiene
EDK2_PARITY_BAD=()
EDK2_PARITY_READY=no
# Le prove unitarie di coreboot del progetto (tests/drivers, tests/device): il
# make di coreboot le compila per l'host e le esegue, e fallisce se una non passa
COREBOOT_UNIT_TESTS=(tests/drivers/efivars-test tests/drivers/smmstore_options_lock-test
	tests/drivers/smmstore_options_lock_two-test tests/drivers/smmstore_reclaim-test
	tests/device/ddr3-test)
cmd_coreboot_unit_test() {
	need_prepared
	local t log="${WORK}/coreboot-unit-test.log"
	say "coreboot-unit-test: ${COREBOOT_UNIT_TESTS[*]}"
	for t in "${COREBOOT_UNIT_TESTS[@]}"; do
		make -C "${TREE}" -s "${t}" > "${log}" 2>&1 || {
			grep -E "ERROR|LINE|FAILED|error" "${log}" | head -20 >&2
			die "coreboot-unit-test: ${t} non passa (${log})"
		}
		# make esce con 0 anche quando una prova fallisce: conta l'esito di
		# cmocka, non quello di make
		if grep -qE '^\[  (FAILED|ERROR) ' "${log}" || ! grep -q '^\[  PASSED  \]' "${log}"; then
			grep -E "ERROR|LINE|FAILED|error" "${log}" | head -20 >&2
			die "coreboot-unit-test: ${t} non passa (${log})"
		fi
		echo "  ok  ${t}: $(grep -c '^\[       OK \]' "${log}") prove passate"
	done
}

cmd_edk2_parity() {
	need_prepared
	if [ "${TOOLCHAIN}" = crossgcc ]; then
		xgcc_ok || die "crossgcc mancante in ${XGCC}: prima tools/build.sh toolchain"
		export PATH="${XGCC}/bin:${PATH}"
	fi
	local base other v k a b re
	base="$(edk2_base)"
	if [ "${base}" = package ]; then other=mrchromebox; else other=tianocore; fi
	# l'altro EDK2, una volta per tutte le board
	if [ "${EDK2_PARITY_READY}" != yes ]; then
		if [ "${base}" = package ]; then
			prepare_edk2_mrchromebox "${EDK2_MRCHROMEBOX_COMMIT}"
		else
			prepare_edk2_upstream
			edk2_upstream_carry
			edk2_package
		fi
		EDK2_PARITY_READY=yes
	fi
	v="${VARIANTS[0]}"
	k="$(bkey "${v}")"
	a="${TREE}/build-${k}"
	b="${TREE}/build-${k}-${other}"
	VBOOT_KEYS_REAL=no
	say "edk2-parity ${v}: con l'EDK2 dei defconfig (${base}, $(edk2_rev | cut -c1-12))"
	variant_config "${v}"
	clean_ipxe
	if ! mk "${k}" -j"${JOBS}" > "${a}/make.log" 2>&1; then
		grep -n -i -B2 -A6 'error' "${a}/make.log" | tail -n 60 > "${a}/errors.log" || true
		failure_report "edk2-parity ${v}" "${a}/errors.log" "${a}/make.log"
		die "edk2-parity ${v}: build fallita (build-${k}/make.log nell'albero)"
	fi
	rm -rf "${b:?}"
	mkdir -p "${b}"
	# le righe di Kconfig del defconfig di build-<variante>, i "# CONFIG_X is
	# not set" compresi (il W541 tiene cosi' NO_POST spento, per CMOS_POST),
	# senza i commenti che defconfig_kept cercherebbe nel .config; l'altro
	# EDK2 al posto di questo
	if [ "${base}" = package ]; then
		say "edk2-parity ${v}: con l'EDK2 di MrChromebox ${EDK2_MRCHROMEBOX_COMMIT:0:12} e patches/edk2"
		{
			grep -E '^(CONFIG_|# CONFIG_[A-Za-z0-9_]+ is not set$)' "${a}/defconfig" \
				| grep -v -E '^CONFIG_EDK2_(REPO_|REPOSITORY=|TAG_OR_REV=|PLATFORM_DSC=|PACKAGES_PATH=)'
			echo "CONFIG_EDK2_TAG_OR_REV=\"${EDK2_MRCHROMEBOX_COMMIT}\""
		} > "${b}/defconfig"
	else
		say "edk2-parity ${v}: dal package su TianoCore ${EDK2_UPSTREAM_TAG}"
		{
			grep -E '^(CONFIG_|# CONFIG_[A-Za-z0-9_]+ is not set$)' "${a}/defconfig" \
				| grep -v -e '^CONFIG_EDK2_TAG_OR_REV=' -e '^CONFIG_EDK2_REPO'
			printf '%s\n' "${EDK2_PACKAGE_CONFIG[@]}"
		} > "${b}/defconfig"
	fi
	mk "${k}-${other}" defconfig KBUILD_DEFCONFIG="build-${k}-${other}/defconfig" > "${b}/defconfig.log" 2>&1 \
		|| { cat "${b}/defconfig.log"; die "edk2-parity ${v}: make defconfig con ${other} fallito"; }
	defconfig_kept "${b}" || die "edk2-parity ${v}: il .config con ${other} non ha tutto il defconfig"
	# le opzioni del payload: le stesse, fuori dal repository e dal commit
	re='^(# )?CONFIG_EDK2_(REPO_|REPOSITORY|TAG_OR_REV|PLATFORM_DSC|PACKAGES_PATH)'
	if ! diff <(grep -E '^(# )?CONFIG_EDK2_' "${a}/.config" | grep -Ev "${re}") \
		<(grep -E '^(# )?CONFIG_EDK2_' "${b}/.config" | grep -Ev "${re}"); then
		die "edk2-parity ${v}: le opzioni EDK2 dei due .config non sono le stesse (sopra: < ${base}, > ${other})"
	fi
	if ! mk "${k}-${other}" -j"${JOBS}" > "${b}/make.log" 2>&1; then
		grep -n -i -B2 -A6 'error' "${b}/make.log" | tail -n 60 > "${b}/errors.log" || true
		failure_report "edk2-parity ${v} con ${other}" "${b}/errors.log" "${b}/make.log"
		die "edk2-parity ${v}: build con ${other} fallita (build-${k}-${other}/make.log nell'albero)"
	fi
	# le opzioni con cui il Makefile di coreboot ha costruito i due payload
	# (da "#####": make vi scrive davanti, sulla stessa riga, i controlli di
	# checktools)
	diff <(sed -n '/##### edk2 Build Summary #####/,/Toolchain:/p' "${a}/make.log" | sed 's/^.*#####\( edk2\)/#####\1/' \
			| grep -Ev 'Repository|Branch|Packages path|Payload:') \
		<(sed -n '/##### edk2 Build Summary #####/,/Toolchain:/p' "${b}/make.log" | sed 's/^.*#####\( edk2\)/#####\1/' \
			| grep -Ev 'Repository|Branch|Packages path|Payload:') \
		|| echo "  !!  ${v}: le opzioni della build di EDK2 sono diverse (sopra)"
	if cmp -s "${a}/UEFIPAYLOAD.fd" "${b}/UEFIPAYLOAD.fd"; then
		echo "  ok  ${v}: i due UEFIPAYLOAD.fd sono uguali byte per byte ($(stat -c %s "${a}/UEFIPAYLOAD.fd") byte, sha256 $(sha256sum < "${a}/UEFIPAYLOAD.fd" | cut -c1-16))"
	else
		echo "  NO  ${v}: i due UEFIPAYLOAD.fd sono diversi"
		python3 "${O}/tools/fv-diff.py" "${a}/UEFIPAYLOAD.fd" "${b}/UEFIPAYLOAD.fd" || true
		EDK2_PARITY_BAD+=("${v}")
	fi
}

# I comandi di una board (config, roms, repro, menu, smoke) per ogni board
# di --board; gli altri una volta, per tutte
each_board() {
	local b
	for b in "${BOARDS[@]}"; do
		use_board "${b}"
		[ ${#BOARDS[@]} -eq 1 ] || say "board ${b} (${BOARD_NAME})"
		"$@"
	done
}
for c in "${CMDS[@]}"; do
	case "${c}" in
		prepare)       cmd_prepare ;;
		toolchain)     cmd_toolchain ;;
		config)        each_board cmd_config ;;
		roms)          each_board cmd_roms ;;
		repro)         each_board cmd_repro ;;
		menu)          each_board cmd_menu ;;
		smoke)         each_board cmd_smoke ;;
		update-test)   cmd_update_test ;;
		edk2-unit-test) cmd_edk2_unit_test ;;
		coreboot-unit-test) cmd_coreboot_unit_test ;;
		edk2-upstream) cmd_edk2_upstream ;;
		edk2-parity)
			each_board cmd_edk2_parity
			[ ${#EDK2_PARITY_BAD[@]} -eq 0 ] \
				|| die "edk2-parity: il payload del package non e' quello dell'EDK2 di MrChromebox: ${EDK2_PARITY_BAD[*]}" ;;
		keys)          cmd_keys ;;
		toolchain-key) cmd_toolchain_key ;;
	esac
done
