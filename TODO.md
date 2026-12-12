# Next actions

Ordered by the phase gates in [project-brief.md](project-brief.md): do not
start a phase before the previous one boots on hardware.

## Done (2026-08-30)

- [x] GitHub repo `ringvold/nerves_system_tachyon` created, `origin` updated,
      `main` pushed
- [x] Manufacturing/provisioning data backed up
      (`~/tachyon-backups/2026-08-30/manufacturing_backup_*.zip` — copy it
      off-machine!) and EDL mode + flashing verified end-to-end
- [x] Stock updated: SysCon 1.0.20, then Ubuntu 24.04.4 beta (desktop, RoW)
      flashed — kernel `6.8.0-1058.59+particle1`, U-Boot+GRUB boot chain
- [x] Full partition recon on hardware (`~/tachyon-backups/tachyon-recon-*/`):
      24.04 keeps the gen-1 GPT; rootfs on old `system_a` (sda11), ESP on old
      `boot_b` (sdg25), U-Boot embedded in `xbl_a/b` via
      patchxbl.py+qtestsign (`tachyon-u-boot` install.sh)
- [x] fwup layout redesigned against the verified GPT: keep p1-p10, split
      `system_a` into p11 uboot_env / p12 boot / p13-14 rootfs_a/b / p15 data
- [x] SSH access as `particle@192.168.11.199` (key installed)

## Pre-hardware-flash (do now)

- [x] Re-pin kernel: done several times since; `nerves_defconfig` is on
      `stable-6.8.0-1058.59particle11`, the kernel of stock 1.2.30
      (2026-12-10)
- [x] First full system build PASSED (2026-08-30, Mac/Docker): env-SCSI
      U-Boot patch compiles, kernel builds from the harvested device config
      + fragment, artifact packaged. Fixes recorded in git history
      (xxd Docker image, device kernel config base, PCS_XPCS/certs/iris
      fragment disables). Desktop (distrobox) build also set up
      (GNU install + mise OTP 29)
- [x] Kernel VERIFIED ON HARDWARE (2026-08-31): our 6.8.12 Image boots the
      stock Ubuntu userspace via a GRUB test entry — Wi-Fi (ath11k), DRM and
      182 modules load. Lesson: initrd-less boot requires root=PARTUUID=/dev
      paths, never root=UUID= (kernel can't resolve fs UUIDs). Our kernel-tree
      DTB also verified (booted via GRUB devicetree command)
- [x] Particle debug adapter received and verified (2026-09-04): both TTYs
      work at 115200 (`cu.usbserial-…0` = SysCon, `…1` = Linux/U-Boot
      console); full PBL→SBL→U-Boot→kernel boot log captured in
      `~/tachyon-backups/serial-logs/`. Secure Boot: Off confirmed in SBL log

## Phase 1 — Boot our things (reversible steps first)

- [x] U-Boot serial console verified: autoboot interrupt (1 s window) works;
      `scsi scan` numbering CONFIRMED — `scsi 0` = LUN 0 = /dev/sda
      (device 0 size 30599168×4096 matches), devices 1-6 = LUN 1-6.
      Stock env captured (618 bytes, `bootcmd=bootefi bootmgr`, env "in
      nowhere"). LESSON: U-Boot dev:part strings parse the partition number
      as HEX (`0:11` → "Invalid partition 17"); partition 11 is `0:b`.
      Fixed in uboot.env (`bootpart=0:c`) and nerves.fragment
      (`CONFIG_ENV_SCSI_HW_PARTITION="0:b"`)
- [x] Our Buildroot kernel booted MANUALLY from the U-Boot prompt
      (2026-09-04): `ext4load scsi 0:b` (kernel 41.5 MB in 50 ms) + our DTB,
      `booti` → Ubuntu userspace, no GRUB involved. U-Boot's FSG MAC fixup
      also runs in the booti path (ft_board_setup) — Wi-Fi MAC
      e8:8d:a6:6b:4e:51 verified in the booted system. Serial input needs
      char pacing (~20 ms/char, no flow control)
- [x] OUR U-BOOT INSTALLED AND RUNNING FROM XBL (2026-09-04): rebuilt with
      `0:b` + `CONFIG_BOOTDELAY=1`, installed via Particle's install.sh
      `--device` flow (qtestsign clone in /tmp/qtoolsign on device; xbl_a =
      /dev/sdc1, xbl_b = /dev/sdb1). Verified on serial: our banner
      (Jul 15 2026 build date), "Loading Environment from SCSI" → bad-CRC
      fallback to the built-in Particle default env (p11 is still ext4) →
      bootefi bootmgr → stock GRUB → stock Ubuntu boots normally. FSG MAC
      fixup and the 1 s autoboot window both work. Stock xbl_a/b backups:
      device ~/xbl_*-stock.backup + Mac ~/tachyon-backups/2026-09-04/
- Standing rule, not a task: keep a battery attached (SysCon fake-battery
  bug: without one, `reboot` powers the board off)

Phase 1 gate PASSED: our U-Boot runs from flash, our kernel+DTB boot from
the U-Boot prompt. Phase 2 (repartitioning) is unlocked.

## Phase 2 — Nerves on flash (gated on Phase 1 booting)

- [x] Repartitioned LUN 0 on hardware (2026-09-04): RAM-booted our Buildroot
      rootfs as initramfs from the U-Boot prompt (`booti <kernel> <initrd> <dtb>`,
      `rdinit=/bin/sh`), ran support/phase2-install.sh (sgdisk delete p11 →
      create p11-p15, then `fwup -t complete`). GPT verified exactly as
      designed; fwup reported Success. Added BR2_PACKAGE_GPTFDISK for sgdisk
      on the target. Stock Ubuntu is now gone; EDL restore is recovery
- [x] Two boot-model bugs found & fixed (2026-09-04), NOT yet re-verified on
      hardware:
      1. fwup FAT is 512-byte-sector only; U-Boot refuses FAT whose sector
         size != device's 4096 ("FAT sector size mismatch (fs=512,dev=4096)").
         FIX: no filesystem on p12 — kernel+DTB are raw_write'n at fixed
         offsets (KERNEL_A/B, DTB_A/B in fwup-common.conf) and read with
         `scsi read` in uboot.env. LBAs there = fwup 512-byte offsets / 8.
      2. Particle's U-Boot defconfig drops `saveenv` ("Unknown command").
         FIX: CONFIG_CMD_SAVEENV=y in uboot/nerves.fragment — needs a U-Boot
         REBUILD + REINSTALL into XBL (patchxbl needs python3, not in the
         rescue rootfs — plan the reinstall path). Until then nerves_init's
         saveenv fails but is non-fatal (`;`-separated), so A/B boot state
         won't persist yet
- [x] AUTOMATIC BOOT CHAIN VERIFIED (2026-09-04 late): fixed in place from
      the U-Boot prompt — kernel/DTB `ext4load`ed from p10 and `scsi write`n
      raw to KERNEL_A/DTB_A, new uboot-env.bin sent with `loady` (ymodem via
      lrzsz `lsz --ymodem` on ONE bidirectional port FD, logger stopped
      first) and `scsi write`n to p11 LBA 0x124B00. From reset, with no
      manual input: env loads from SCSI → `scsi read` kernel + DTB →
      `Starting kernel` → squashfs root → erlinit. Stops only at
      "erlinit: Erlang installation not found" because the bare system
      image has no OTP/app — expected. Board parked at the U-Boot prompt.
      Gotchas: 0x124800 ≠ 1198848 (it is 0x124B00) — one env write landed
      in the tail of p10 (stock userdata; harmless for Nerves, but treat
      p10 as possibly damaged). SysCon brownout (vbat < 2046 mV floor)
      powered the board off during a pause — attach a battery
- [x] Build a real firmware (done: the `tachyon_hello` example app, first
      install by EDL bundle, updates by `mix upload`): minimal Nerves app (nerves_pack/nerves_ssh)
      with this system as a path dep → `mix firmware` → rootfs with OTP +
      release. Then get it onto the device — no network in Nerves yet, so
      either `loady` p13 at a high baud (921600+; ~130 MB), fastboot from
      U-Boot, or — preferred — EDL via Particle CLI's bundled qdl:
      `support/edl/gen-rawprogram0.sh <images> ` then
      `particle flash --tachyon prog_firehose_ddr.elf rawprogram0-nerves.xml`
      (LUN 0, Nerves sectors only; firehose elf ships in the CLI assets and
      every OS package zip). VERIFIED ON HARDWARE 2026-09-04: `particle
      flash --tachyon <bundle dir>` (support/edl/make-bundle.sh) flashed all
      six entries in 8.9 s (rootfs at 59 MB/s) with a single LUN0 XML and no
      patch files; the board then booted the identical Nerves chain. This is
      the initial-install path. Long term: Wi-Fi firmware → `mix upload`
      over SSH. Stock Ubuntu is not worth preserving — only avoid bricking
      (EDL is ROM+SysCon, unaffected by anything we write to LUN 0/XBL;
      factory restore = stock zip flash + `particle tachyon restore`)
- [x] Rebuild + reinstall U-Boot with CONFIG_CMD_SAVEENV, then verify A/B
      upgrade + revert on hardware (saveenv works; revert verified
      2026-11-18, see below)
- [x] Verify `mix upload` / SSH via nerves_ssh works end-to-end (the normal
      way of updating the board since November 2026)

## DECISION PENDING (2026-09-05): which stock line to base on

The board was factory-reset to `tachyon-ubuntu-24.04-RoW-headless-1.2.24`.
The 1.2.x line ("new-BP", Quectel r108 baseband, built by tachyon-composer)
is a different platform from the 1.1.x line everything above was verified on:

- Boot chain is **XBL → Qualcomm UEFI (`uefi.elf`, LUN 6 `uefi_a/b`) → GRUB
  on the `efi` ESP → Linux**. No U-Boot anywhere; `xbl.elf` (840 KB) has no
  xbl_core slot, so patchxbl fails on it. The legacy U-Boot-in-XBL path
  (our Phase 1/2) only exists on the 20.04-base 1.1.x packages.
- LUN 0 layout is composer's `partition_ufs.xml`: p1 `efi` 512 MiB ESP
  (sectors 6-131077), p2 `persist` (131078-138757), p3 `misc`
  (138758-139013), p4 `system` (139014-end). Our fwup offsets (gen-1 p11
  at 1198848 etc.) do not apply; Nerves would carve p4 into
  uboot_env/boot/rootfs_a/rootfs_b/data (p4-p8).
- Firmware set lives on LUN 6 (uefi/tz/hyp/aop/devcfg/dtb/core_nhlos...),
  all TEST-signed with sectoolsv2 by the composer (Secure Boot is off).

**DECIDED + VERIFIED 2026-09-05: option 1 works.** `support/edl/bin2elf.py`
wrapped u-boot-dtb.bin as a PT_LOAD at 0x9fb00000, `qtestsign -v6 uefi`
signed it, EDL wrote it to uefi_a (LUN 6 sector 17094) and uefi_b (92706),
and from reset XBL runs OUR U-Boot: banner, env-SCSI probe (no p11 on this
layout → default env), autoboot → `bootefi bootmgr` → stock GRUB → stock
kernel. The stock 1.2.24 kernel then panics in qcom_iris (a stock issue;
our kernel has iris disabled) and loops — parked at the U-Boot prompt.
No XBL patching anywhere. Recovery bundle with stock uefi.elf:
~/tachyon-backups/phase2/uefi-test/bundle-stock-uefi-recovery.

**DONE 2026-09-05 (late): NERVES BOOTS ON 1.2.x FROM ONE EDL FLASH.**
Layout re-based (p4 uboot_env … p8 data, see README), U-Boot env on
`0:4`, `support/edl/make-bundle.sh` builds `nerves-bundle-1.2.x.zip`
(uefi_a/b + LUN 0 GPT + patch0 + p4-p8). `particle flash --tachyon` of
that zip on the 1.2.24 board (10 entries, 13 GPT patches) → from reset:
XBL → our U-Boot → env from p4 → `scsi read` kernel/DTB → kernel →
squashfs root → erlinit ("Erlang installation not found": no app yet).
One fix was needed on the way: U-Boot's LMB picked 0xbb6d4000 (top of
DRAM bank 0) to relocate the FDT and that faults on the 1.2.x firmware
(protected region not in our DT; the kernel DTB is byte-identical to the
stock 1.2.24 one, so it is purely a U-Boot placement issue) →
`fdt_high=initrd_high=0x27f000000` in uboot.env (saveenv'd on the board
too). `saveenv` works. Board parked at the U-Boot prompt.

**DONE 2026-09-05 00:55: IEx ON THE TACHYON.** App project
`~/code/nerves/tachyon_hello` (nerves_pack + nerves_ssh, this system as a
path dep, only the :tachyon target — the other official systems pin a
different nerves_system_br and break lock resolution). `mix firmware` →
`support/edl/fw-to-images.sh` → `make-bundle.sh` → one EDL flash →
`iex(1)>` on the serial console with Toolshed. Phase 2's "boot Nerves from
rootfs_a" is complete.

**Wi-Fi status 2026-09-05 18:20 — SOLVED (13 BSS on Nerves).** The fix
needs TWO firmware files, both shipped by `support/firmware/harvest.sh`:
(1) the newer `amss.bin` from `/lib/firmware/ath11k/QCA6698AQ/hw2.1`
(WLAN.HSP.1.1-04604, 2025, fw_version 0x110891fc) instead of the
`/vendor/wlan/amss20.bin` that stock symlinks in (2024, 0x112b7fff), and
(2) a single-board `board.bin` = the NON-HLOS `wlan/bdwlang.elf`
(md5 ef28d009). The `board-2.bin` container has no entry for this unit, so
without a `board.bin` ath11k aborts with "failed to load board data file:
-2" and the interface vanishes. Proven on hardware with the
firmware_class custom-path trick before committing to a rebuild: raw
`iw dev wlan0 scan` returns Sirkelbakke, Skogsyn, CampLyngdal2 and more.
harvest.sh now requires `BOARD_BIN=<bdwlang.elf>` and ships it as a real
`board.bin` (no /vendor-mount dependency for Wi-Fi). Next: point
vintage_net at the network and confirm association + DHCP, then `mix
upload` over SSH.

Then: A/B upgrade + revert on hardware (saveenv works now), `mix upload`
end-to-end over SSH.

Options considered:
1. **U-Boot as the UEFI payload** (preferred to investigate): wrap
   u-boot-dtb.bin as an ELF loaded at 0x9fb00000 (where stock uefi.elf
   loads; the legacy xbl_core U-Boot ran at 0x9fc00000), sign with
   `qtestsign -v6 uefi`, write to `uefi_a`/`uefi_b` via EDL. Keeps the whole
   verified env-SCSI/fwup/A-B design and drops XBL patching entirely.
   Unknown until tried: XBL's acceptance (address/signature) and the entry
   environment. Recovery: EDL-flash stock uefi_a/b (or full stock zip).
2. No U-Boot: UEFI + GRUB/EFI-stub from the ESP. Would need a new A/B
   design (GRUB env, whole-ESP raw writes since fwup FAT is 512-byte) —
   large redesign.
3. Stay on 1.1.x (flash back to 1.1.43): everything works today, but that
   line is retired upstream.

Done meanwhile: U-Boot rebuilt with saveenv actually compiled in
(uboot/0002 patch: ENV_IS_IN_SCSI excluded from ENV_IS_DEFAULT — that
def_bool silently kept ENV_IS_DEFAULT=y and compiled saveenv out).
support/edl now has gen-gpt0.py, patch-xbl.sh and a full make-bundle.sh
(GPT + xbl + p11-p15, verified against the 1.1.43 pieces) — they encode
the gen-1 layout and need re-basing if option 1 or 2 is chosen.

## Phase 3 — Peripherals (gated on Phase 2)

- [x] **Qualcomm IPC stack: rmtfs + pd-mapper + tqftpserv (modem up,
      2026-11-17).** Packaged in `package/` (qrtr v1.2, rmtfs v1.3 with a
      patch dropping libudev, pd-mapper v1.1, tqftpserv v1.3) plus libqmi
      for `qmicli -d qrtr://0`. qrtr-ns is not needed (in-kernel since
      v5.7). Verified on hardware: with the three daemons running the modem
      goes `online` and registers on LTE through the eSIM. What it takes,
      mirroring stock's setup-modem-symlinks.sh + units:
        - a directory with `modemst1 modemst2 fsg fsc` symlinks to the block
          devices (no udev, so no /dev/disk/by-partlabel; labels come from
          /sys/class/block/*/uevent), then `rmtfs -P -o <dir> -s`. `-s`
          starts the modem remoteproc (the kernel does not auto-boot it) and
          stops it again on exit.
        - `tqftpserv` (replaces stock's proprietary qcom-rfs-server): serves
          MCFG from /vendor/modem and needs a writable /var/lib/tqftpserv
          (a link to /root/tqftpserv in the overlay). Without the writable
          dir the modem boots but parks in operating mode `offline`.
        - `pd-mapper`.
      Start the daemons BEFORE the modem: an rmtfs that cannot open the EFS
      links sends the modem into a crash loop. The example app does all of
      this in `TachyonHello.Modem`.
- [ ] rmtfs runs read-only (`-r`), so the modem's EFS writes stay in RAM.
      Stock runs it writable against modemst1/2 on LUN 5. Measured
      2026-11-18: read-only costs nothing visible at boot (modem up at 6 s,
      data connected 36 s after boot), so there is no reason yet to take the
      risk of writing LUN 5. If it is ever switched: backups are
      `particle tachyon restore` from the manufacturing backup, plus raw
      copies of fsc/fsg/modemst1/modemst2 taken 2026-11-18.
- [x] A/B revert verified on hardware (2026-11-18): with
      nerves_fw_validated=0 on a booted slot, U-Boot prints "Reverting to
      partition A", saves the environment and boots the other slot.
- [x] Watchdog (2026-11-18): there is no hardware watchdog for Linux. The
      APSS watchdog node is "reserved" (owned by the Gunyah hypervisor), so
      QCOM_WDT never binds. The kernel now builds in the software watchdog
      with NOWAYOUT; nerves_heart feeds /dev/watchdog0 (60 s). Verified:
      with the heart process frozen and the modem online, the board
      restarted by itself after about 65 s.
- [x] 2026-12-12: after a `mix upload` the board did not return and the
      LED was solid red; one press of the power button started it on the
      new firmware. Not a new fault: the battery was not attached, and
      without one `reboot` powers the board off (the SysCon fake-battery
      bug, see the standing rule above). Solid red is what that looks like.
      The battery capacity then reads 100 and is not a measurement.
- [ ] Reboot hang: seen twice. On 2026-12-10, on stock 1.2.30, a reboot
      right after switching the eSIM profile ended with "watchdog did not
      stop" and a silent console, LED green, until a power cycle; the next
      reboot, with the console logged, was normal. First seen once
      (2026-11-17) after the modem daemons were
      started by hand from IEx and a reboot followed with the modem online:
      no "reboot: Restarting system", hard power cycle needed. Not
      reproduced since: supervised shutdown (modem stop takes about 8.5 s,
      close to erlinit's 10 s graceful timeout) and a SIGKILLed Erlang VM
      both reboot cleanly. The software watchdog should now break such a
      hang, but that exact case is untested.
- [ ] A real hardware watchdog needs the Gunyah watchdog driver from newer
      upstream kernels backported to this 6.8 tree; the software watchdog
      cannot catch a kernel that hangs with interrupts off.
- [x] Battery data: with pd-mapper running,
      `/sys/class/power_supply/qcom-battmgr-bat/{capacity,status}` answer
      (100 / Full, verified 2026-11-17) instead of `EAGAIN`.
- [x] Cellular data call, first version (2026-11-17): done with
      ModemManager's qcom-soc plugin over D-Bus, which needed
      `--report-kernel-event` calls (no udev) and a use-after-free patch.
      Superseded by the native stack below; kept here because
      ModemManager's source was the reference for the message sequence.
- [x] Cellular through VintageNet (2026-11-18): the example app gives the
      bearer's route and DNS to `VintageNet.RouteManager`/`NameResolver` and
      runs an internet checker on the link. Verified failover: with wlan0
      deconfigured, HTTP and DNS keep working over the cellular link, and
      move back when Wi-Fi returns.
- [ ] APN: use the modem's own attach profile (seen: `kddi.m2m.drei.at`,
      from the eSIM profile). `ksx.global.data` (the stock NetworkManager
      profile) worked on 2026-11-17 but was answered with "activation
      rejected" on 2026-11-18, also after hours of rest; not understood.
- [x] VintageNet technology (2026-11-18): the example app's
      `TachyonHello.VintageNetCellular` is configured on `rmnet_ipa0`
      (`VintageNet.configure("rmnet_ipa0", %{type: ...})`). It runs the
      connect logic as a VintageNet child; traffic uses the dynamic
      `qmapmux*` link and its connection status is reported for
      `rmnet_ipa0` too. Verified: connects 17 s after boot, deconfigure
      disconnects the bearer and removes the route, configure reconnects.
- [x] **ModemManager + D-Bus replaced by a native Elixir stack
      (2026-12-07).** The example app talks QMI to the modem itself and the
      system no longer builds ModemManager or D-Bus (libqmi stays for
      `qmicli` debugging). Pieces, all in the app:
        - `TachyonHello.QRTR`: AF_QIPCRTR through Erlang's `:socket` with the
          raw family number (42), plus the name-service lookup. No C.
        - `TachyonHello.QMI`: sends the `qmi` library's codec requests over
          it (no QMUX header, no control service, no client IDs).
        - `TachyonHello.QMI.DataPort`: the requests the library lacks (DPM
          open port, WDS bind mux data port, packet service status) and a
          WDA set-data-format with the right QMAPv5 value.
        - `TachyonHello.Rmnet`: creates the rmnet link with an rtnetlink
          message through `:socket` (busybox `ip` has no rmnet type).
      Connect sequence: DPM open port (IPA endpoint IDs from sysfs, swapped)
      -> WDA raw IP + QMAPv5 -> rmnet link `wwan0`, mux ID 1 -> WDS bind mux
      -> start network -> current settings. Verified on hardware: connected
      11 s after boot with no ModemManager, HTTP and DNS over `wwan0`,
      failover from Wi-Fi. The modem keeps the connection only while the
      QMI client's socket exists.
- [ ] Report upstream to nerves-networking/qmi: `:qmap_v5` is encoded as 6
      (that is QMAPv2; QMAPv5 is 9) in WirelessDataAdmin, and the WDS packet
      status indication parser raises on unknown technology names (seen:
      0x8881). Offer the QRTR transport and the DPM/bind-mux requests.
- [x] Modem and cellular code moved into a library (2026-12-08):
      `tachyon_cellular` (pushin.eu/ringvold/tachyon_cellular, Apache-2.0), namespace
      `TachyonCellular`. Apps add `{TachyonCellular.Modem, []}` to their
      supervision tree and configure `{"rmnet_ipa0", %{type:
      TachyonCellular}}`. The module names in the notes above
      (`TachyonHello.QRTR`, `.QMI`, `.Rmnet`, `.Cellular`, ...) are now
      `TachyonCellular.QRTR`, `.QMI`, `.Rmnet`, `.Connection`. The example
      app builds against it; verified on hardware (connected 10 s after
      boot, traffic over `wwan0`).
- [x] Cellular status (2026-12-09): `TachyonCellular.Network.info/0` and
      `signal/0` give operator, MCC/MNC, registration, roaming, technology,
      band and signal levels. Verified on hardware (Telia, LTE and 5G NSA).
- [ ] Drive the status LED from the cellular status (the SysCon
      `:cellular` pattern exists).
- [x] IPv6 over cellular (2026-12-09): the connection is dual stack by
      default (a second QMI data client for IPv6, address and default
      route on `wwan0`, IPv6 DNS). Verified on hardware: HTTP over both
      IPv4 and IPv6 through `wwan0` on Telia.
- [x] GNSS (2026-12-09): `TachyonCellular.GNSS` runs a positioning session
      on the QMI location service (LOC, 0x10) and keeps the latest fix and
      the satellites in view. Verified on hardware with an antenna at a
      window: a fix about 30 s after boot, 7-8 m accuracy, 16 satellites
      (GPS, GLONASS, BeiDou). Without an antenna, or away from a window,
      the modem reports no satellite at all. The modem sends the expanded
      satellite list (TLV 0x11).
- [x] SMS (2026-12-09): `TachyonCellular.SMS` sends, lists, deletes and
      receives text messages over the QMI messaging service (WMS, 0x05),
      one message per send. Verified on hardware with the Telia data eSIM:
      a sent message arrived on a phone, and three replies were stored in
      the modem and read back (GSM alphabet with Norwegian letters). The
      modem refuses a list request without the message tag. Deleting and
      the notification to subscribers on arrival are verified too. Stored
      messages did not survive a reboot (the modem's memory, with `rmtfs`
      read-only), so handle them as they arrive.
- [x] eSIM management (2026-12-08): `lpac` (Buildroot package, with
      libcurl) reaches the built-in Kigen eUICC through the modem with its
      QMI-over-QRTR backend:
      `LPAC_APDU=qmi_qrtr LPAC_HTTP=curl UIM_SLOT=1 lpac chip info` and
      `lpac profile list` work. The eUICC supports additional profiles. As
      shipped it holds three: a Kigen test profile (disabled), an
      operational profile with provider "*" (disabled) and "3 AT" (enabled),
      which is the one whose APN is `kddi.m2m.drei.at`. That the other
      operational profile is disabled is the likely reason
      `ksx.global.data` gets rejected. Downloading and enabling a new
      profile works: a Telia Norway consumer eSIM was installed with
      `lpac profile download -a <activation code>` and
      `lpac profile enable <iccid>`, then
      `VintageNet.configure("rmnet_ipa0", %{type: TachyonCellular, apn:
      "telia"})` and a reboot; the board registers on its home network
      without roaming and carries traffic over `wwan0`. With that profile
      the modem adds a 5G NR cell under load (NSA): NR RSRP -89 dBm, SNR
      31 dB, and about 290 Mbit/s on a 25 MB download. The library wraps
      lpac as `TachyonCellular.ESIM` (profiles, download, enable, disable,
      delete).
- Physical SIM (slot 2) is not planned: the holder has to be soldered on.
- [ ] ath11k enables 802.11 power save by default, which makes the board
      slow or unreachable for incoming traffic. The example app turns it off
      (`TachyonHello.WiFiPowerSave`); consider a system-level default.
- [x] Prebuilt system artifacts (2026-12-08): release `v0.1.0` on
      pushin.eu carries `nerves_system_tachyon-portable-0.1.0-0CDF77C.tar.gz`
      and `artifact_sites` points there. Verified from a copy of the example
      app with empty caches and a git dependency on the tag: Nerves
      downloads the artifact and builds firmware in about a minute. The
      artifact includes the harvested firmware (maintainer's choice, see
      support/firmware/NOTICE.md). To cut the next release: bump VERSION,
      commit, build once with firmware_extra/ present (the tarball lands in
      ~/.nerves/dl), tag that exact commit, `pun release create <tag>
      <tarball>`. The artifact name contains a checksum over the files in
      `package_files` (README.md and mix.exs included), so the tag must be
      the commit the artifact was built from. The release is marked
      prerelease until that build has been run on hardware.
- [x] Inherited rpi5 tags removed from the local clone (2026-12-10). The
      only tags, locally and on the remote, are `v0.1.0`, `v0.1.1` and
      `v0.2.0`. A fresh clone from Pushin never had the others.
- [ ] `mix tachyon.bundle --flash` checks the board before writing
      (2026-12-10): it runs `particle tachyon identify` and goes on only
      when the board reports Ubuntu 24.04 (the 1.2.x layout), refuses
      another OS, and wants `--force` when the OS cannot be told (which is
      also how a board already on Nerves looks). Checked against the real
      output of `identify` for a board on Nerves (no `OS Version` line, so
      "unknown"; its `Image: 1.2.30` line is from the Particle cloud, not
      from the board). The output for a board on stock Ubuntu has not been
      run through it; the expected line is from the CLI's source. Still missing: comparing the sector
      numbers of `uefi_a`/`uefi_b` on the board with the bundle's. The
      Particle CLI reads the board's GPT but does not print it, and its
      `qdl` is not reachable from outside the CLI, so that needs our own
      `qdl` (upstream linux-msm/qdl) and a `<read>` of the LUN 6 GPT.
- [x] Install on a board on stock 1.2.30 (2026-12-10): works, see the
      result below. The partition layout
      is verified identical between 1.2.24 and 1.2.30 (2026-12-08: all
      rawprogram/patch/partition XML files byte-identical, GPT images differ
      only in GUIDs). Compared further on 2026-12-09 (RoW packages):
        - `nonhlos.img` (modem, Wi-Fi and Bluetooth firmware, our
          `/vendor`): all 293 files identical.
        - Firmware in the root filesystem (what `harvest.sh` takes): 291
          files, the same names and links; only the ADSP and CDSP images
          differ, and they carry the same Qualcomm version string
          (ADSP.HT.5.5.c8-00217-KODIAK-1), so a rebuild or re-signing.
        - Boot chain: tz, hyp, xbl_config, shrm, cpucp, qupv3fw and imagefv
          differ only in a signature-sized tail; xbl, aop and devcfg have
          small real changes; uefi.elf differs (we replace it).
        - Devicetree: 23 lines of real change (camera regulators, a CAMSS
          clock and power-domain fix, battery charge current levels); the
          rest is added `__symbols__` for overlays.
        - Kernel particle7 to particle11: camera, DisplayPort/USB-C,
          battery and a crypto CVE backport. We built particle6 up to
          v0.1.1; main builds particle11 (2026-12-09, verified on the
          1.2.24 boot chain: boot, Wi-Fi, cellular, IPv6).
        - SysCon firmware package 1.0.52 to 1.1.1.
      Result (2026-12-10): the board was flashed with stock 1.2.30 and then
      with a bundle built against it (kernel particle11, firmware harvested
      from 1.2.30). Boot, reboot, Wi-Fi, cellular data over IPv4 and IPv6,
      battery data, the SMS service and the GNSS session all work. The
      system is now pinned to 1.2.30. SysCon firmware stayed at 1.0.52
      (stock reports it up to date; 1.1.1 is the version of Particle's
      SysCon package, not of the firmware).
      Seen on the way, both stock behaviour: Ubuntu switched the active
      eSIM profile to "3 AT" (roaming, IPv4 only), and on one of two boots
      the stock kernel loaded on top of the rmtfs memory so the modem
      stayed down (HOWTO-build.md, "Boot Ubuntu once").
      One reboot under Nerves did not come back (console silent after
      "watchdog did not stop", LED green) right after switching the eSIM
      profile; a second reboot with the console logged was normal. Not
      reproduced, cause unknown.
- [ ] How the SysCon firmware gets updated on stock is not pinned down
      (seen 2026-12-10: at boot, stock compares the SysCon version with
      its own and skips when up to date; `particle-tachyon-syscon.sh`)
      (during `particle tachyon setup`, or on Ubuntu's first boot); it went
      from 1.0.19 to 1.0.20 around the 24.04 install on the development
      board.
- [ ] CI releases (set up 2026-12-08, not yet run; since 2026-12-10 the
      workflow starts by hand only, so that pushing a tag does not load the
      runner): `.github/workflows/
      release.yml` builds the system from scratch on the self-hosted
      "homelab-nomad" runner when a `v*` tag is pushed, harvests the
      firmware from the stock package, and attaches the artifact to the
      release as a prerelease (`support/ci/publish-release.sh`). The
      repository is in the "Homelab" runner group. Still needed before the
      first run: the repository secret `RELEASE_TOKEN`, and a runner with
      enough room (the job needs roughly 8 GB of memory and 60 GB of disk;
      the Nomad job gives it 1.5 GB, 4 GB at most, on a 4 GB VM). The
      workflow is untested; expect to fix things on the first tag.
- [x] Kernel debug info off (2026-12-10): CONFIG_DEBUG_INFO (DWARF5) and
      BTF were inherited from the Ubuntu config. Without them the kernel
      build directory is 4.8 GB instead of 23 GB and the build volume 15 GB
      instead of 32 GB; the kernel image is the same size. Verified on
      hardware. The rest of the 12 800-line Ubuntu config is untouched;
      trimming it to what the board uses is a separate, riskier job.
- [x] Follow a newer stock base (2026-12-10): pinned to 1.2.30 with kernel
      particle11. Released as v0.2.0 (artifact 0B913A8, built from scratch):
      the example app downloads it from the tag, and that firmware runs on
      the board (Wi-Fi, cellular IPv4 and IPv6, battery data).
- [ ] Upstream what we carry: the `ENV_IS_IN_SCSI` backport (Particle's
      U-Boot fork).
- [ ] Test GPIO/I2C/SPI on the 40-pin header with circuits_* (check TXS0108E
      level-shifter behavior)

## nerves_system_br 1.36.1 (2026-12-10)

- [x] Moved from 1.34.1 to 1.36.1 and verified on the board (fw 2cc555d5):
      see CHANGELOG, "Unreleased". Built on a Linux machine in 18 minutes
      (about an hour in Docker on the Mac); the artifact checksum is the
      same on both, so the Mac accepts an artifact built there.
- [ ] `linux/nerves.fragment` has a fixed path,
      `CONFIG_EXTRA_FIRMWARE_DIR="/nerves/env/nerves_system_tachyon/rootfs_overlay/lib/firmware/updates"`.
      That is where the Nerves Docker runner mounts the source tree, so the
      kernel build stops ("No rule to make target ... qupv3fw.elf") when
      the tree is anywhere else: a native Linux build, and the CI workflow,
      which checks out into the runner's workspace. Workaround: mount or
      check out the tree at that path. Fix: set the option from Buildroot
      at build time (a `LINUX_KCONFIG_FIXUP_CMDS` hook in `external.mk`
      using `$(NERVES_DEFCONFIG_DIR)`).
- [ ] GNSS fix not re-tested on this firmware (board indoors).
- [x] v0.3.0 released (2026-12-10) and verified on the board from the
      published artifact; `tachyon_hello` is on it, with Erlang 29.2 on the
      host as in the system.
