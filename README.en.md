# ath12k / WCN7850 (FastConnect 7800): 5 GHz disappears on 6.17+ / 7.x kernels

**[Русская версия: README.ru.md](README.ru.md)**

**TL;DR:** On kernels 6.17 and newer (regression introduced by `0d777aa2ca77` and friends),
Qualcomm WCN7850 / NCM8x5 adapters lose the 5 GHz band ~1 minute after boot: the
firmware reports the country regulatory domain (802.11d), the driver collapses its
frequency range to 2402–2482 MHz, and every 5 GHz channel is dropped from the
channel list pushed to firmware. Symptoms: `received scan start failure event` in
dmesg, 5 GHz networks vanish from scan results. An upstream fix exists (see below)
but has not reached all distro kernels yet. This repo provides the patched-module
build recipe for Arch / CachyOS.

## Symptoms

```
kernel: ath12k_wifi7_pci 0000:0b:00.0: received scan start failure event   # repeats
```

- Scans show 2.4 GHz networks only.
- 5 GHz networks are visible only for the first minute after the driver loads
  (or after `modprobe -r ath12k_wifi7 ath12k && modprobe ath12k_wifi7`), then disappear.
- An explicit 5 GHz scan returns nothing while 2.4 GHz works:

```bash
iw dev wlan0 scan freq 5180 5200 5220 5240 | grep -c '^BSS'   # 0
iw dev wlan0 scan freq 2412 2437 2462       | grep -c '^BSS'  # >0
```

## Root cause

`ath12k_regd_update()` computes `ar->freq_range` — the frequency range the driver
pushes to firmware together with the channel list. After the 802.11d event (the
firmware tells the driver the country regulatory domain, ~7–60 s after load):

1. `reg_freq_{2,5,6}ghz` live in `struct ath12k_base` (per device), although they
   describe a single radio — events for another radio clobber them.
2. The 5 GHz branch is skipped whenever the radio "supports 6 GHz"
   (`ar->supports_6ghz` used as a proxy). For single-pdev devices (WCN7850: one
   radio covering 2.4/5/6 GHz) that proxy is wrong.

Result in domains without 6 GHz rules (BY, EG, CN…): `freq_range` collapses to
`2402-2482 MHz`, firmware stops scanning 5 GHz, and 5 GHz scan requests are rejected
with `WMI_SCAN_REASON_INTERNAL_FAILURE`.

Affected: kernels containing `0d777aa2ca77` ("fix mac pdev frequency range update") —
roughly 6.17+ / 7.x (confirmed by A/B reports: 6.14 works, 6.17 and 7.0 do not).

## Upstream

- The proper fix: **`wifi: ath12k: fix lost 5 GHz range by tracking reg ranges per radio`**
  (Ahmed Essam, 2026-10-27, `Cc: stable@vger.kernel.org`, Reviewed-by Qualcomm) —
  <https://lore.kernel.org/all/20261027015919.277156-1-mrmrmidoessam@gmail.com/>
- Original report and a simpler variant of the patch:
  <https://lore.kernel.org/all/20260715065218.41232-1-gsh20040816@gmail.com/>
- Related reports: <https://bugzilla.kernel.org/show_bug.cgi?id=220431> (earlier
  iteration), <https://bugs.launchpad.net/bugs/2162643>

Once the fix lands in stable kernels and your distro packages, remove the override
described below and everything resolves itself.

### Upstream status (checked 2026-12-01)

- Patch is **Reviewed-by Qualcomm but not merged yet**: it is not in `torvalds/linux`, not in
  the wireless/ath maintainer trees, so no released kernel and no distro package carries it.
  Searching GitHub for the commit message returns only mailing-list archives
  (`lore-kernel-org-archives/*`), i.e. the discussion, not the code. Expect it in `-rc`/stable
  within weeks after merging — until then this workaround is the only way to get 5 GHz back.
- One caveat when reading other reports: Launchpad bug 2162643 describes the *same symptom*
  but attributes it to a stale WCN7850 firmware blob (`HMT.1.1.c5`, 2025-05-17) on Ubuntu 24.04.
  That is a different failure mode. If your firmware is already `HMT.1.1.c7-00108`
  (build 2026-03-06) — as `dmesg`/`journalctl -k` `fw_build_id` will tell you — and 5 GHz still
  dies ~1 minute after boot, updating firmware will not help: that is the kernel regression
  fixed by the patch above.

## Workaround: patched module (Arch / CachyOS)

`rebuild.sh` in this repo will:

1. download the kernel source tarball for your kernel version from kernel.org;
2. apply `fix-5ghz.patch` (a copy of the upstream patch, included here) to
   `drivers/net/wireless/ath/ath12k/`;
3. build `ath12k.ko` and `ath12k_wifi7.ko` against your distro kernel headers
   (important: build with the same compiler the kernel was built with — on CachyOS
   that is `CC=clang LD=ld.lld`, and the clang version must match `CONFIG_CC_VERSION_TEXT`);
4. install them into `/usr/lib/modules/<ver>/updates/`, which takes precedence over
   `kernel/...` (note: Arch's `kmod` ships with builtin path = `updates` only, so
   the `extra/` directory is ignored);
5. run `depmod -a` so `modprobe` picks up the patched build.

```bash
git clone https://github.com/CeruleanAugust/ath12k-wcn7850-5ghz-fix
cd ath12k-wcn7850-5ghz-fix
sudo ./rebuild.sh
# then reboot, or apply immediately:
sudo modprobe -r ath12k_wifi7 ath12k && sudo modprobe ath12k_wifi7
```

Verification:

```bash
iw dev wlan0 scan freq 5180 5200 5220 5240 | grep -c '^BSS'   # must be >0
journalctl -k --since "-2 min" | grep 'scan start failure'    # must be empty
```

To watch the driver's actual frequency-range decisions (needs `CONFIG_ATH12K_DEBUG`, after
`modprobe ath12k`):

```bash
sudo sh -c 'echo 0x10 > /sys/module/ath12k/parameters/debug_mask'   # ATH12K_DBG_MAC
journalctl -k -f | grep 'freq limit updated'
# healthy after the 11d update: 2402->2482 MHz *and* 2402->5710 MHz (BY) / 2402->5330 MHz (EG)
# broken: only 2402->2482 MHz
```

### Important

- The override is installed **per kernel version**. After every kernel update,
  re-run `sudo ./rebuild.sh`, or check whether the upstream fix has arrived.
- Rollback: delete `updates/ath12k.ko` and `updates/ath12k_wifi7.ko`, then `depmod -a`.
- Helpful but not curative: `iw dev wlan0 set power_save off`.

## Tested on

| | |
|---|---|
| Hardware | MSI board + Foxconn TCM-CN7850 (FastConnect 7800, `17cb:1107`, subsystem `105b:e0f7`) |
| Kernel | linux-cachyos 7.3.6-3 (clang 23.1.5, LTO/Propeller) |
| Firmware | WLAN.HMT.1.1.c7-00108 (linux-firmware 20261019) |
| Reg. domain | BY |

After the fix: full scans keep returning 5 GHz BSSes after the 11d update (2 of 12 in this
environment); with `ATH12K_DBG_MAC` (`debug_mask=0x10`) the range after the 11d event is
`2402->2482 MHz` **and** `2402->5710 MHz` instead of collapsing to 2.4 GHz only; association to a
5 GHz AP works (channel 44, 160 MHz, HE 2x2, 576 MBit/s); `scan start failure` count is zero.

## License

Text and scripts: MIT. The kernel patch (fix-5ghz.patch): GPL-2.0, authorship per
the Signed-off-by lines in that file.
