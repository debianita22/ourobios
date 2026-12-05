# The native RAM init (`nri`)

The `nri` variant trains the memory with coreboot's native RAM init (NRI)
instead of Intel's `mrc.bin`. Upstream still labels it *[NOT COMPLETE]*: it
trains enough to boot and to resume from S3, while some of the steps that
the MRC uses to widen the margins, save power and shorten latencies are not
public yet. This page lists what runs, what this project adds, what is still
missing, how the two compare on the W541, and how to measure them on the
same machine.

- [What runs](#what-runs)
- [On the W541](#on-the-w541)
- [XMP profiles](#xmp-profiles)
- [Measuring](#measuring)
- [Limits](#limits)

## What runs

At the coreboot pin of the releases (26.09-959 for v1.8.0, in development; 26.09-607 for v1.6.2 and v1.7.0; 26.09-517 for v1.6.0 and v1.6.1; 26.09-438 up to v1.5.0, 26.09-280 up to v1.3.10-rc11), the NRI runs:

- SPD, memory clock, timings, controller and memory map, JEDEC init;
- sense amplifier offsets, receive enable, read MPR, write leveling;
- read and write timing centering and read voltage centering, one
  dimension at a time (1D);
- comp optimisation, late command training (CMD/CTL/CLK);
- alias check, ECC scrub (ECC DIMMs only);
- fast boot and S3 resume from the saved training.

This project adds:

- **patch 0086**, the DRAM voltage from the SPDs: 1.35 V when every DIMM
  runs at it (DDR3L), as `mrc.bin` sets it on the W541
  (`PCU_DDR_VOLTAGE` = 1); the code assumed 1.5 V on non-ULT Haswell, and
  the voltage selects the settings of the memory I/O. From v1.8.0 the
  devicetree of the W541 gives it (patch 0315, `ddr_voltage_mv` 1350):
  the board feeds its slots 1.35 V only, whatever the modules say;
- **patch 0087**, a memory test after training: every bank of every rank
  written and read back with the controller's test engine (REUT), and the
  training redone once when a step or the test fails. Upstream saves
  whatever the training produced and boots on it;
- **patch 0088**, a shorter read round trip: the receive enable training
  keeps the read data in the I/O two qclks or more longer than it needs to,
  for the board layout; after the command training, the IO latencies and
  round trip latencies go down one qclk at a time while a write and read
  test passes on every rank, and one qclk goes back as a guard band
  ([On the W541](#on-the-w541) for what `mrc.bin` does there). A training
  redone after a failed memory test leaves them as trained;
- **patch 0185**, from v1.4.0, the rank mapping fix of Angel Pons,
  upstream change [96694](https://review.coreboot.org/c/coreboot/+/96694)
  (Code-Review +2, not merged yet when v1.4.0 came out), taken as it is. The
  1D margin training selects the rank under test as logical rank 0 and
  loads its register file; the REUT start address of logical rank 0 is 0,
  which the code took for a 1:1 mapping, so the read timing, write timing
  and read voltage centering of ranks 1-3 of each channel ran with the
  register file of rank 0. The W541 [below](#on-the-w541) has four ranks
  per channel. The read MPR training passes the rank itself and is not
  affected;
- **patch 0186**, the revision of the saved training at 3 (2 since patch
  0008): the fast boot compares only the DIMMs and the processor, so
  without it a slot with 0185 could boot on a training that the code
  before it saved, the other slot after a vboot fallback included, and
  the other way round. The first boot of a v1.4.0 slot trains once (*MRC:
  version mismatch: 2 vs 3*, or *no data* after a capsule, which empties
  the cache anyway);
- **patch 0188**, a DIMM with more than 10 column address bits left out.
  Haswell (not its ULT parts) addresses DDR3 chips with 10, and a 16 GiB
  SO-DIMM of 8 Gb x8 chips has 11, which the controller maps wrongly: with
  the NRI the margins look fine, then the graphics come out mangled,
  memtest86+ crashes and the OS hangs
  ([coreboot ticket 626](https://ticket.coreboot.org/issues/626)), and the
  memory test of patch 0087 goes through the controller, so it cannot see
  a column bit that the controller never drives. Such a DIMM is left out
  with an error that names its slot (`CH0S0: DIMM ignored, 11 column
  address bits, Haswell has 10`), printed again once CBMEM is up, since
  the early console of a training boot loses its start, and the laptop
  boots on the others; with none left the RAM init stops on unsupported
  memory. It is not quite an empty slot: the module stays on the bus and
  its mode registers are never written. `mrc.bin` and the Lenovo firmware
  do not support such DIMMs either;
- **patch 0189**, the timestamps of the RAM init, `TS_INITRAM_START` and
  `TS_INITRAM_END`, as the `mrc.bin` path records them: `cbmem -t` lists
  *before RAM initialization* and *after RAM initialization* on a training
  boot, a fast boot and an S3 resume, and `tools/hw-report.py` times
  MEM-01 and BOOT-02 from them. The span leaves out what the native path
  runs before it, the wait for the ME (up to 1 s), the check for a
  replaced processor (up to 50 ms) and the early PCH and DMI init, which
  `mrc.bin` does inside its own span: the RAM init times of the two
  variants do not compare one to one.

From v1.7.0, **patches 0275-0279**: an XMP profile of the modules as an
option, off by default ([XMP profiles](#xmp-profiles)), and the SPD decoder
among the sources that the version of the saved training hashes. And
**patch 0280**, the write Vref of the DIMMs centred, the first of the
steps listed as missing below. The modules sample what is written to them
against a reference voltage that the processor makes, one per channel;
the NRI set it to the middle of its range and no step moved it. After the
command training, the step sets the reference of each channel to every
value of the register in turn (-54 to +54) with a write and read test on
every rank at each, and leaves it at the centre of the values at which all
the ranks of the channel pass. A channel keeps the reference it had
unless the passing range holds that reference, ends within the range of
the register on both sides and is at least 8 steps wide, and the test
passes again at the centre. A training redone after a failed memory test
does not run it, as with patch 0088. The log has the range of each
channel, the write voltage margin, which nothing measured before:

```sh
sudo cbmem -1 | grep 'WRV:'     # on the boot that trained
sudo python3 tools/ddr-report.py | grep VREF_ADJUST   # vref_dq_ch0_ctrl, vref_dq_ch1_ctrl
```

In one dimension, at the write timing already trained: `mrc.bin` goes on
to centre timing and voltage together. On the W541 with v1.7.0-rc1
(MEM-14, [docs/tests/v1.7.0/w541-nri](tests/v1.7.0/w541-nri/README.md)):

| Training | Channel 0 | Channel 1 |
|---|---|---|
| the first | eye -16 to 23, 39 steps: Vref 3 | eye -17 to 15, 32 steps: Vref -1 |
| a second | eye -15 to 23, 38 steps: Vref 4 | eye -17 to 19, 36 steps: Vref 1 |
| `mrc.bin` | +3 | +2 |

The references are the same after a reboot, a cold boot and a resume
from S3, the memory test passes and 30 minutes of `stress-ng --vm
--verify` find nothing. With the reference at 0, where it was, the
nearest edge of the eye was 16 and 15 steps away; at the centre it is 19
and 16: the step moves little on this machine, and what it adds is the
measure. The RAM init of a boot that trains takes 0.98 s with it (0.83 s
with v1.6.0 on the same machine), 0.11 s from the saved training as
before. rc1 logged *Vref circuit N failed to converge* once per channel,
at the move from 0 to -54: a move of more than one step takes the
circuit longer than the 50 µs upstream gives it, so from rc2 such a move
waits for its done bit for up to 10 ms (`set_dimm_vref()`).

And **patch 0290**, the command Vref centred the same way, the second of
the missing steps. The command, address and control inputs of the
modules have one reference for both channels, which the NRI also left
in the middle of its range; the command training finds its timings with
that reference 8 steps to each side, wherever in its eye it is. After
that training, the step sets the reference to every other value of its
range, runs a JEDEC init (a module that took a command for another one
is in no known state) and the test of the command training on every
rank, and leaves the reference at the centre of the values at which both
channels pass. It stays as it was unless the passing range holds it,
ends within the range on both sides and is at least 20 steps wide, and
the test passes at the centre with the reference 8 steps to each side,
as the timings were found. A training redone after a failure does not
run it. `mrc.bin` ends at -3. On the W541 with v1.7.0-rc2 (MEM-15): eye
-40 to 30, 70 steps, reference -5, and -4 at a second training; the same
after a reboot, a cold boot and a resume; the RAM init of a boot that
trains 1.10 s:

```sh
sudo cbmem -1 | grep 'CMDV:'    # on the boot that trained
sudo python3 tools/ddr-report.py | grep VREF_ADJUST   # vref_ca_ctrl
```

The third of the missing steps, the write to read turnaround between
ranks (`tWRRD_dr`, `tWRRD_dd`: 4 clocks here, the sum of the JEDEC
times, 3 with `mrc.bin`). A scan with the turnaround test of the REUT
(patches 0298 and 0300, rc3 and rc4, out of the series) found nothing to
measure: every form of the test passed at every value down to 0, as the
controller keeps a spacing of its own (MEM-16,
[docs/tests/v1.7.0/w541-nri](tests/v1.7.0/w541-nri/README.md)). The MRC
of the Lenovo firmware of the W541 does not scan, as its code shows: its
turnaround step tries the JEDEC value minus one clock and keeps it if
the turnaround test passes with the read and write timing moved by 7 PI
ticks and the read and write voltage by 7 Vref steps, to each side, one
at a time. **Patch 0303** (`HASWELL_NRI_TURNAROUND`, from v1.7.0-rc6)
does the same after the round trip step:

```sh
sudo cbmem -1 | grep 'TAT:'     # on the boot that trained
```

**What the MRC does that the NRI did not** was read in its code, the
`MemoryInit` module of the stock firmware of the W541 (GNET94WW): its
table of steps, and in each the margin parameters, the tests, the loop
counts and the ranges. Against the dump of `mrc.bin` on the same
machine ([below](#on-the-w541)) it explains what differed:

- the **write and command Vref**: the MRC sets them with its margin
  search (edges confirmed and interpolated on the error count), the
  write Vref on three write timings with all ranks at once, where the
  scans of patches 0280 and 0290 test each value once; the result moved
  by up to 3 steps between trainings, and with 3 the write margins of
  channel 1 were lopsided. **Patch 0304** adds the MRC's centring after
  the scans;
- the **read Vref per bit**: the MRC centres the receiver offset of each
  bit on the read data after the write Vref, then the reference of each
  byte on three read timings. The NRI kept what the sense amplifier
  training sets, from one sample of each value on the receivers alone.
  **Patch 0305** (`HASWELL_NRI_READ_VREF`);
- the **signal settings of each byte** (its power training): write drive
  strength and equalisation, read termination and receiver bias, which
  `mrc.bin` leaves different per byte on the W541 (the read termination
  of bytes 5 to 7 of channel 1, the narrowest with the NRI, 3 to 7 codes
  stronger than the others), where the NRI sets the same for all.
  **Patch 0306** (`HASWELL_NRI_OPT_PARAMS`), without the weight of the
  power;
- the **termination of the DIMMs** (RTT_NOM, RTT_WR), which the MRC
  tries per channel with the read and write margins, and the **read ODT
  window** of each byte (when the ODT and the sense amplifiers turn on,
  and for how long), which it narrows after the round trip step: the
  NRI wrote fixed values. **Patch 0310**, under the same option; the
  chosen termination is kept in the saved training;
- the rest matched: the 2D timing centring of patch 0295 has the MRC's
  weights and points; the sense amplifier training takes one sample
  per value in the MRC too.

**The narrow reads of channel 1 after a power-up** were not the
training. With rc5 to rc12 channel 1 came out of some trainings with
its reads 2 to 4 PI ticks and 5 to 9 Vref steps narrower, two margins
of its first DIMM at or below the retrain limit: every training right
after a power-up (a capsule's reset, a power cycle, a boot from off),
never one after a warm reset (7 of 7 against 12 of 12, 2026-11-13). Not
the temperature (hot and cool warm resets alike), not time or the ZQ
calibration (nothing within the boot widened them). The dGPU: the EC
powers it on at power-up and keeps the state of the boot before across a
warm reset, and `mb_late_romstage_setup()` turned it off, as the
*Dual graphics* option (off) asks, only after the RAM init. So the
trainings after a power-up ran with the dGPU powered, the others
without, and the board always runs without. With the dGPU powered on
from Linux before a warm reset the training came out as narrow, with it
off as wide (4 of 4). **Patch 0309** sets the dGPU power in a new hook
right before the RAM init (`mb_pre_raminit_setup()`, both RAM inits), so
the training sees the board as it runs; the version of the saved
training changes with it, so the W541 trains once more.

The results of these steps are logged again at the end of the training
(**patch 0302**), as the console before CBMEM loses the lines of the
steps before the 2D centring:

```sh
sudo cbmem -1 | grep -A24 'NRI summary'
```

And the first of the upstream author's unpublished steps, which he put on
Gerrit on 2026-11-06 and 10 as work in progress (CB:97117, 97118, 97119,
97246, 97267; **patches 0291-0295**, his, as they are there): the
parameters and the library that measure a margin (how far a timing or a
voltage can move before the test of the REUT sees errors), the retrain
margin check and the 2D centring of the read and write timing with the
per-bit deskew. As uploaded, `get_ber_margin_ch()` never returned (his
own comment on CB:97118: the margin check hangs in its first test): the
check that ends a search was reached only by the search of the command
Vref. **Patch 0296** lets every search reach it, starts each within the
range, and bounds the three searches of the file, so that one that does
not end says so instead of hanging the boot. **Patch 0297** puts the two
steps behind options, off by default:

- `HASWELL_NRI_MARGIN_CHECK`, on in the `nri` variant: after the other
  steps, the read and write margins of every rank, in time (PI ticks,
  64 per bit) and in voltage (steps of the reference), each side, in the
  log, with a warning for those below the retrain limits of the MRC (9
  ticks, 16 steps). Only a report: it is the measure for every later
  step, the 2D centring first. On the W541 with v1.7.0-rc3 (MEM-17,
  [docs/tests/v1.7.0/w541-nri](tests/v1.7.0/w541-nri/README.md)): every search ended, and channel 1 came out the
  narrower one, its first DIMM most: three voltage margins at 14 and 15
  steps, below the limit of 16, and the read timing of C1R0 off centre,
  16 ticks to the left and 11 to the right;
- `HASWELL_NRI_2D_TIMING`, on in the `nri` variant from v1.7.0-rc4: it
  centres the read and the write timing again, first in one dimension
  with the per-bit deskew, then at seven reference voltages around the
  trained one, weighted by the height and the width of the eye. It
  rewrites the per-bit deskew, which the 1D training of the NRI leaves
  at 0 for the reads (so as not to use up the range of the read strobe
  delay) and neutral for the writes; the registers are in the saved
  training, so the fast path restores them. **Patch 0299** corrects its
  units: after the centring of a byte it moved the stored margins by ten
  times the shift. Its own measure is MEM-18: the margins of MEM-17
  before and after, the memory test, `ddr-report.py --compare`. Not run
  in a training that is done again after a failure. With rc4 every eye of
  channel 0 got wider and the write voltage margins of its ranks 2 and 3
  even, channel 1's first DIMM lost some read width, and the write Vref of
  channel 1 missed its 50 µs to settle three times during the scan: from
  rc5 **patch 0301** waits for a late move up to 10 ms and 1 ms more, and
  a second training of the same candidate tells the spread from the
  effect.

```sh
sudo cbmem -1 | grep -A8 'Margin: RdT'   # on the boot that trained
```

And, for both variants, **patch 0187**: SMBIOS (type 17) takes the size
and ranks of each slot from the field of the memory controller that
belongs to it, as the NRI makes the larger DIMM of a channel its DIMM A
whichever slot it is in; `dmidecode -t 17` then shows each slot with its
own module. With equal DIMMs, as on the W541 below, the records stay the
same.

Missing: the steps the upstream author lists as implemented in his tree and
not published yet ([coreboot ticket 461](https://ticket.coreboot.org/issues/461)),
which widen the margins and lower the power of the memory interface; none
of them is needed to boot. On the W541, `mrc.bin` leaves the results of
each of them in the registers:

- timing and voltage centering together (2D): the write and the command
  Vref of the DIMMs are centred from v1.7.0 (patches 0280 and 0290), each
  in one dimension;
- power training: read ODT, drive strength, transmit and receive
  equalisation, receive bias, ODT and sense amplifier windows per byte (at
  rest the two variants draw the same, as far as the battery reading can
  tell: [On the W541](#on-the-w541));
- the deskew of each bit within a byte (the 1D training of the NRI keeps
  the read offsets at zero on purpose, so as not to use up the range of
  the read strobe delay, and the write ones neutral; the 2D centring of
  patch 0295 trains them, from v1.7.0-rc4);
- turnaround optimisation: on the W541 only write to read between ranks
  differs, 3 clocks with `mrc.bin` and 4 here; patch 0303 sets it as the
  MRC does (above), from v1.7.0-rc6.

With two DIMMs per channel the NRI runs the commands at 2N, by a TODO in
`lookup_timings.c` written before the late command training existed;
`mrc.bin` does the same on the W541.

## On the W541

i7-4810MQ with four 8 GiB DDR3L-1600 dual-rank SO-DIMMs (two per channel,
four ranks each), `nri` slot of v1.3.9-rc2 and rc3 (rc3 with patch 0088)
tried with `update.py other-slot`:

- the first boot trains (black screen meanwhile), tests every bank of the
  four ranks of both channels (*Memory test passed*) and saves the training;
  the next boots take the fast path (2.8 s to the payload);
- the eye widths of the 1D training, in PI ticks (64 ticks per unit
  interval, 625 ps at DDR3-1600): read timing 28-44 per byte, write timing
  29-45, read voltage 43-100 half steps; command, control and clock 90-127
  of 128 at 2N. The NRI fails the training below 8;
- patch 0088: an IO latency of 3 passes the read test on both channels and
  2 fails; with the guard band the round trips end at 44 and 45 qclks, with
  IO latencies of 4 and rt_iocomp 21, the values of `mrc.bin` on this
  machine;
- `stress-ng --vm 4 --verify` under load, 30 minutes over 5 GB and 30
  minutes over 18.6 GB (75% of the free memory), without errors (rc3);
- suspend to RAM (S3) and resume, rc2 and rc3: after the wake the
  registers are the trained ones, the shorter round trips included.

These figures predate patch 0185: on these DIMMs the read and write timing
and the read voltage of ranks 1-3 were centred with the register file of
rank 0. They are to be measured again with v1.4.0 (MEM-06 of
[docs/testing.md](testing.md#memory-and-training-cache-mem)).

The registers after `mrc.bin` (v1.3.9-rc1) and after the NRI (rc3), from
`ddr-report.py`:

| | `mrc.bin` | NRI |
|---|---|---|
| Voltage, CL-tRCD-tRP-tRAS, tFAW, tRFC | 1.35 V, 11-11-11-28, 24, 208 | the same |
| Refresh interval (2x refresh, `ENABLE_DDR_2X_REFRESH`) | 3.9 µs | the same |
| Command rate | 2N | the same |
| Turnarounds rank to rank (read/read, write/write, read/write) | 6, 7, 11 | the same |
| Turnaround write to read, other rank | 3 | 4 |
| tXP (power down exit) | 6 | 5, the JEDEC minimum |
| Round trip, channel 0 / 1 (qclk) | 44 / 45 | 44 / 45; 49 / 49 without patch 0088 |
| IO latency + rt_iocomp | 4 + 21 | 4 + 21; 7 / 6 + 23 without patch 0088 |
| Write Vref channel 0 / 1, command Vref | +3 / +2, -3 | 0, 0; from v1.7.0-rc1 the write Vref is trained, 3 / -1 and 4 / 1 in two trainings (patch 0280); the command Vref from rc2 (patch 0290), -5 and -4 in two trainings |
| Transmit equalisation | 51-56 per byte | 59 |
| Read ODT offsets, drive offsets per byte | -6..+1, -3..+3 | 0, 0 |
| Per bit deskew, read and write | trained | none |

Without patch 0088 the round trip is the only difference that changes how
fast the memory answers: 5 and 4 qclks, 3.1 and 2.5 ns per read. The
receive enable delays are the same with both, within 4 PI ticks, and so is
round trip minus IO latency minus rt_iocomp (19 qclks on channel 0, 20 on
channel 1): `mrc.bin` keeps the read data in the I/O for a shorter time.
Patch 0088 brings the NRI to the same latencies, and from Linux the reads
take as long as with `mrc.bin` (on battery, Firefox closed, at rest):

| | `mrc.bin` | NRI (rc3) |
|---|---|---|
| Read latency, `mem-latency` (median / minimum of 9 runs) | 90.8 / 90.7 ns | 91.3 / 90.3 ns |
| Package power, `idle-report` (60 s) | 2.07 W | 1.99 W, 1.91 W |
| Battery power, `idle-report` (60 s) | 13.4 W | 15.6 W, 11.8 W |
| Package in PC6 | 86 % | 89 % |

The two NRI figures are two runs one after the other: the battery reading
moves more between them than between the two variants, and the package
power follows how busy the machine was (more Wi-Fi and display traffic in
the `mrc.bin` run). At rest the memory moves about 100 MB/s and the package
spends most of the time in PC6, so the settings that the power training
tunes, which spend energy on data transfers, have little to show there.
The RAPL DRAM domain does not compare: `mrc.bin` programs other energy
weights (2.9 W against 1.6 W).

## XMP profiles

From v1.7.0 the `nri` variant has *Hardware* → *Memory* → *Memory profile*:
*SPD (JEDEC)*, the default, or *XMP profile 1* or *2*. With a profile, the
native RAM init takes the timings and the memory clock from that profile of
the modules instead of from their SPD, and trains as it always does: the
steps, the memory test after them (patch 0087) and the shorter round trip
(patch 0088) are the same. With the default nothing changes but the version
of the saved training (one training at the first boot). `mrc.bin` has no
such option.

**Not tried on a machine yet.** The four modules of the W541 of the port
carry the JEDEC part of the SPD of a Samsung OEM module, DDR3L-1600 at
1.35 V; whether they have an XMP profile is not known, as the records
have their bytes 0 to 127 only:

```sh
sudo modprobe at24
sudo cat /sys/bus/i2c/drivers/at24/*-0050/eeprom | xxd -s 176 -l 80
```

`0c 4a` as the first two bytes is a profile; byte 178 says which
profiles are enabled and for how many modules per channel, byte 185 the
voltage of the first (`27` 1.35 V, `2a` 1.5 V). Without a profile only
the default and the refusals below can run on that machine.

The profile is used when:

- every module has it, enabled, for at least as many modules as its
  channel holds (a profile says for how many modules per channel it is
  meant; the W541 has two per channel when its four slots are full);
- its voltage is not above what the board feeds: 1.35 V when every module
  is DDR3L, as on the W541, 1.5 V otherwise. Nothing in the firmware can
  raise the memory voltage, so a profile for 1.5 V or 1.65 V on DDR3L
  modules is refused;
- otherwise all the modules run at the timings of their SPD, and the log
  says which condition failed (`sudo cbmem -1 | grep "Memory profile"`).

What is taken from it, and what is not:

- the cycle time selects the standard speed that it allows, as for an SPD:
  an XMP 1.3 profile carries fine offsets and gives its speed exactly (patch
  0275); an older one for DDR3-1866 or faster often says 1.125 ns or 1.0 ns
  in units of 1/8 ns, slower than the kit is sold as, and then runs one
  standard speed lower (DDR3-1600 for 1.125 ns) with the profile's timings.
  The firmware takes the module at its word and does not guess the speed
  on the box;
- up to the speed the processor says it supports (`CAPID0_B`, for each
  reference clock), unless it allows memory overclocking (`CAPID0_A`);
  `sudo setpci -s 00:00.0 e4.l e8.l` reads the two: bit 3 of the first is
  the overclocking, bits 6:4 of the second the limit with the 133 MHz
  reference (5 is DDR3-1600, 4 DDR3-1866, 3 DDR3-2133, 0 none), bits 23:21
  the one with the 100 MHz reference;
- CL, tRCD, tRP, tRAS, tRC, tRFC, tWR, tRRD, tWTR, tRTP and tFAW, in clocks
  of the clock itself (a time up to 1% over a whole number of clocks takes
  that number: the times of a profile are whole numbers of its clock, and
  rounding would add one to each);
- the command rate when it is slower than the one the NRI chooses (2N with
  two modules per channel and above DDR3-1866), the CAS write latency when
  it is not below that of the speed;
- not its refresh interval, and not its voltage as a setting.

A profile is the module maker's word, and the option is in the variable
store, which only a firmware that boots can change. So the firmware gives a
profile up by itself:

- a training or a memory test that fails twice with the profile marks it
  as failed and resets (a power cycle of the processor, a few seconds):
  the next boot trains with the SPD timings;
- two boots in a row with the profile that do not reach the payload (the
  logo, the setup, the boot manager) do the same at the third;
- the log then says *XMP profile N failed before, using the SPD timings*
  at every boot, until *Memory profile* is set to *SPD* once (which
  forgets the mark) or to the other profile.

A memory that passes all that can still fail under the OS: with a profile
on, run MEM-04 before relying on the machine. If the OS does not boot any
more, the setup still does: set the profile back to *SPD*.

The state is CMOS byte 0x7d: `0xa0` plus bit 4 when the last boot asked for
a profile, bits 3:2 the profile that failed, bits 1:0 the boots not
confirmed (`0xa0` with *SPD*, `0xb0` with a profile after a boot that
reached the payload). Changing the option changes the speed, and the
memory PLL cannot be locked twice: when this boot or the one before asked
for a profile and the PLL is found locked where the boot before left it,
the firmware powers the processor down once (*MPLL locked at multiplier N,
M wanted: resetting*) before it trains. A machine that never had a profile
on never takes that path.

Limits: the DDR3-2400 step is not reached by a profile that says 0.833 ns
(the constant for it in coreboot is one unit shorter; it runs at DDR3-2200
or DDR3-2133), which no SO-DIMM kit asks for; modules with different
profiles are not mixed timing by timing.

## Measuring

`tools/ddr-report.py` reads the registers of the memory controller (read
only) and shows timings, turnarounds, command rate, round-trip and I/O
latencies per rank, the CLK/CMD/CTL delays, the trained delays and Vrefs of
every byte of every rank, and the comp, ODT, equalisation and slew settings.
The difference between two dumps of the same machine is what the steps
missing from the NRI change:

```sh
curl -sSLO https://raw.githubusercontent.com/debianita22/ourobios/main/tools/ddr-report.py
sudo python3 ddr-report.py --save nri.txt     # booted on the nri slot
# back on the mrc slot (update.py other-slot with the mrc image)
sudo python3 ddr-report.py --save mrc.txt
python3 ddr-report.py --compare mrc.txt nri.txt
```

The trained delays change a little from one cold boot to the next with the
same firmware; timings, turnarounds, latencies and electrical settings do
not.

`tools/mem-latency.c` measures how long a read from the memory takes, with
a chain of pointers in random order through a buffer much larger than the
caches; `tools/idle-report.py` the power at idle. The same commands on each
variant, with the machine on the same power source and at rest:

```sh
curl -sSLO https://raw.githubusercontent.com/debianita22/ourobios/main/tools/mem-latency.c
curl -sSLO https://raw.githubusercontent.com/debianita22/ourobios/main/tools/idle-report.py
gcc -O2 -o mem-latency mem-latency.c
./mem-latency                 # median of 9 runs over 512 MiB
sudo python3 idle-report.py --seconds 60
```

Run `idle-report.py` more than once on each variant: on the W541 the
battery reading changed by almost 4 W between two runs of the same
firmware.

## Limits

- The early console keeps 16 KiB. The log of a cold boot training is longer:
  `cbmem -c` reports *Pre-CBMEM romstage console overflowed* and keeps the
  last 16 KiB: on the W541 from the receive enable training on (the eyes,
  the command training, the round trip, the memory test), not the SPD and
  timing part. What must not be lost is said again once the console is in
  CBMEM: a DIMM left out (patch 0188) and, from v1.7.0-rc2, what was
  decided about an XMP profile (patch 0278; rc1 lost those lines on the
  boots that trained).
- S3 resume: tried on the W541 with v1.3.9-rc2 and rc3 (suspend, wake,
  session intact). A report from 2025, with the NRI of that time, had a W541 reboot
  instead of resuming ([coreboot ticket 461](https://ticket.coreboot.org/issues/461));
  patch 0010 resets the machine when the S3 fast path fails.
- A training or a memory test that fails twice stops the boot; on a slot
  under trial, as after `update.py other-slot`, vboot goes back to the other
  slot after two tries ([docs/vboot.md](vboot.md)).
- 16 GiB SO-DIMMs (8 Gb chips, 11 column address bits) do not work on
  Haswell: from v1.4.0 the NRI leaves them out (patch 0188), before it
  booted on them and the memory was corrupted.
- Upstream changes not taken yet:
  [96893](https://review.coreboot.org/c/coreboot/+/96893) starts the
  receive enable training of Haswell from a round trip delta of 0 instead
  of 2, after a decompiled MemoryInit.efi. It was posted on 2026-10-30
  with no review yet, it also changes the ULT value, and on the W541 patch
  0088 already ends at the 4 + 21 of `mrc.bin`
  ([docs/roadmap.md](roadmap.md#upstream-changes-not-taken)).
- The NRI changes of 26.09-517, the pin of v1.6.0 (96645-96647), change
  nothing that the W541 programs: 96645 renames `raminit_status` to
  `nri_status` (patches 0010, 0086-0088 and 0188 rebased onto it), 96646
  fixes the receive clock stage count, which is set on ULT processors
  only, and 96647 the static legs offset, which no step uses, its RdOdt
  path writing the same registers as before. So the training saved by
  v1.4.0-v1.5.0 stays valid (revision 3, no bump): after a vboot fallback
  between a v1.5.x and a v1.6.0 slot either one boots on it (a capsule
  empties `RW_MRC_CACHE` anyway).
- From v1.6.1 (patch 0250) the version is no longer bumped by hand: it is
  `N` in bits 31:24 and 24 bits of an xxh32 of the memory settings of the
  devicetree, seeded with a SHA-256 of the NRI sources, the register
  headers, `raminit_shared.c` and the Kconfig options with `NRI` or
  `RAMINIT` in their name, made at build time. Any change of that code
  trains once (0.7 s on the W541), a slot never restores the data of
  other code, and the capsules leave `RW_MRC_CACHE` as it is. `mrc.bin`
  gets `M` and a key of its inputs (patch 0251).
- The NRI changes between 26.09-517 and 26.09-607, the pin of v1.6.2 (16
  commits: initial Broadwell support with a `bdw` field and a DDRIO
  save/restore layout for it, the DDRIO register offsets refactored, a
  per-channel sub-struct, the DDR3 mode registers and the sense amp test
  unified, the rank mapping fix CB:96694 that was patch 0185 here, and
  CB:96893, the initial round trip delta at 0 on this Haswell instead of
  4, after which the step of patch 0088 may have nothing left to shorten:
  to compare with `ddr-report.py`), change little of what the W541
  programs on Haswell, but they do change the
  sources that the version of the cache hashes: the first boot of a
  v1.6.2 slot trains once (0.7 s), as designed. Patch 0008 stays: the
  per-bit sense amp packing is still wrong upstream. Patches 0008 and
  0086 were rebased onto the refactored code; the rest applied as they
  were.
- Between 26.09-607 and 26.09-959, the pin of v1.8.0, no file of the NRI
  changes upstream, nor any of the other sources that its key hashes
  (the register headers, `raminit.h`, `raminit_shared.c`,
  `memory_profile.h` and the DDR3 SPD decoder), and the Kconfig options
  with `NRI` or `RAMINIT` in their name are the same: the move alone does
  not change `NRI_CODE_KEY`, and a slot of the same series on either pin
  restores the other's training (the patches of v1.8.0 change the key on
  their own, 0315 for one). The one
  change of the Haswell northbridge, `667bb51c`, keeps the display power
  well on after libgfxinit when the Mini-HD audio (0:3.0) is on; it is
  not in the RAM init.
