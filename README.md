# Galaxy S23 Ultra (`SM-S918B` / `dm3q`) High-Frequency PWM Mod (`480Hz / 720Hz / 960Hz`) & Hybrid DC Dimming

> **First open-source, empirically verified high-frequency hardware PWM + Qualcomm SDE Hybrid DC Dimming kernel mod & zero-mount KernelSU WebUI for Samsung Galaxy S23 Ultra (`S6E3HAE` / `AMB681AZ01`).**

If you search for **Galaxy S23 Ultra PWM flicker fix**, **S23 Ultra eye strain**, **240Hz to 960Hz PWM mod**, **S23 Ultra Hybrid DC Dimming**, or **S6E3HAE `0xBD` / Manual AOR**: this repository provides:

- **Clean hardware PWM presets** (`480Hz`, `600Hz`, **`720Hz ★`**, `960Hz` @ `120Hz`; auto-scaled `×0.8` on `96Hz` battery mode) with **zero-stutter in-place patching**, **`0xE1` + `Manual AOR` hard guard**, and **automatic fallback to stock `< 96Hz`** (eliminates YouTube `60fps` & wake green flashes).
- **Lock-free `120Hz/96Hz` TE VSYNC gate** in `sde_encoder_phys_cmd.c` (`7.0ms` @ `120Hz` / `8.8ms` @ `96Hz`) giving clean `8.33ms` VSYNC pacing to SurfaceFlinger and eliminating `wr_ptr_line_count` log spam.
- **Voltage-free `Manual AOR` (`0x98[0x19F..0x1A2]`)** pulse-width compensation so high-PWM modes stay bright with **3×–4× thinner off-pulses** while keeping ON-time strictly `<= 84%` (within factory limits).
- **Qualcomm SDE Hybrid DC Dimming (`dc_dimming`)** to stop PWM duty-cycle widening at low night brightness without grey overlays.
- **Zero-mount KernelSU / APatch WebUI module (`s23u_pwm_control` v1.3.0)** with `skip_mount`, SUSFS-safe design, Arabic/English UI, live `read_mtp` readout, **Safe 6-Second Auto-Revert Test Mode**, and **Expert `0xBD` Lab**.
- **Opt-in by default:** Everything boots at stock (`240Hz`, `dc_dimming=0`, stock `AOR`). DDIC voltage rails (`ELVDD`, `ELVSS`, `VGH`, `VGL`) and permanent OTP/MTP memory are never touched.

| Resource | Link |
| --- | --- |
| Full Guide, Register Table & FAQ (EN + AR) | [docs/S23_ULTRA_PWM_HYBRID_DC.md](docs/S23_ULTRA_PWM_HYBRID_DC.md) |
| KernelSU WebUI Module Source (`v1.3.0`) | [modules/s23u_pwm_control/](modules/s23u_pwm_control/) |
| Prebuilt Flashable Kernel V2.3 + WebUI ZIP | [GitHub Releases (`v2.3-s23u-pwm`)](https://github.com/Akramx15/android_kernel_samsung_sm8550/releases/tag/v2.3-s23u-pwm) |

**Keywords:** `samsung galaxy s23 ultra pwm`, `s23 ultra 480hz 960hz pwm mod`, `s23 ultra dc dimming`, `s23 ultra eye strain fix`, `s6e3hae amb681az01 0xbd manual aor`, `sm8550 dm3q kernelsu webui`, `pwm sensitive oled flicker android 15 16 17`.

---

# GoRhanHee Kernel

<p align="center">
  <img src="assets/gorhanhee-kernel-logo.png" alt="GoRhanHee Kernel logo" width="100%">
</p>

## ⚠️ Disclaimer

- Designed for Samsung stock One UI firmware.
- One UI-based custom ROMs may be incompatible; UN1CA has been tested and confirmed working.
- AOSP builds are experimental and have not been boot-validated.

## 📱 Supported Devices

| Codename | Device | Status |
| --- | --- | --- |
| `dm1q` | Galaxy S23 | ✅ Supported |
| `dm2q` | Galaxy S23+ | ✅ Supported |
| `dm3q` | Galaxy S23 Ultra | ✅ Supported |
| `q5q` | Galaxy Z Fold5 | ✅ Supported |
| `b5q` | Galaxy Z Flip5 | ✅ Supported |

Korean and European variants use the same universal kernel. Device-specific
DTB/DTBO outputs remain separated so overlapping Qualcomm board IDs are never
combined into one ambiguous image.

## ✨ Features

- The `vanilla` build mode does not include KernelSU-Next or SUSFS.
- The `susfs` build mode adds KernelSU-Next and SUSFS 2.4.0 for Android 13 / Linux 5.15.
- Baseband Guard monitors unauthorized writes to protected partition devices.
- DroidSpaces support enables Linux containers through namespaces, IPC, netfilter, and matching DLKM modules.
- NTSync provides kernel synchronization primitives for Wine, Winlator, and GameHub.
- BBRv3 with TCP PLB is available for runtime network congestion control.
- FQ, FQ-CoDel, CAKE, PIE, NAT, IP sets, and IPv6 masquerading are enabled for network policy flexibility.
- Memory paths include optimized memset, memcpy, memcmp, page clearing, alignment, and cache-pressure tuning.
- Scheduler paths include CPU scan-order, cache-hot-buddy, and cpufreq minimum-frequency tuning.
- F2FS and ext4 include garbage-collection, congestion, fsync, and journal-commit tuning.
- Power management includes wakelock, alarmtimer, freeze-timeout, s2idle, and PCI PME wakeup tuning.
- Repetitive IRQ, healthd, logd, and dashd kernel messages are reduced.

## 📚 Credits

- [Android Common Kernel](https://android.googlesource.com/kernel/common/) — Android 13 / Linux 5.15 GKI base.
- [Qualcomm MSM Kernel](https://git.codelinaro.org/clo/la/kernel/msm-5.15) — SM8550 / Kalama platform source.
- [Samsung Open Source Release Center](https://opensource.samsung.com/) — Samsung device kernel source reference.
- [KernelSU-Next](https://github.com/KernelSU-Next/KernelSU-Next) — KernelSU-Next root integration.
- [SUSFS for KernelSU](https://gitlab.com/simonpunk/susfs4ksu/-/tree/gki-android13-5.15) — Android 13 / Linux 5.15 kernel integration reference.
- [KernelSU-Next SUSFS reference patch](https://github.com/xfwdrev/android_kernel_samsung_b4q/blob/sixteen/patches/0001-Enable-SuSFS-2.2.0-KSU-Next.patch) — KernelSU-Next-side SUSFS 2.2.0 integration reference.
- [AnyKernel3](https://github.com/osm0sis/AnyKernel3) — flashable kernel ZIP framework.
- [Baseband Guard](https://github.com/vc-teahouse/Baseband-guard) — Protected partition write monitoring.
- [DroidSpaces OSS](https://github.com/ravindu644/Droidspaces-OSS) — Linux container support reference.
- [Google BBR](https://github.com/google/bbr) — BBR congestion-control reference.
- [WildKernels](https://github.com/WildKernels) — Kernel optimization and feature patch reference.
