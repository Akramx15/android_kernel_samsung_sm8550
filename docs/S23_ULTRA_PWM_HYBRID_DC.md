# Galaxy S23 Ultra (`dm3q` / `S6E3HAE`) High-Frequency PWM + Hybrid DC Dimming

Opt-in kernel display driver patch for Samsung Galaxy S23 Ultra (`SM-S918B`, panel `DM3_S6E3HAE_AMB681AZ01`) built on SM8550 (`GKI 5.15`).

Everything starts **OFF / stock** at boot (`240Hz`, `dc_dimming=0`, stock `AOR`). No DDIC voltage rails (`ELVDD`, `ELVSS`, `VGH`, `VGL`) or permanent OTP/MTP memory are ever touched.

> **Disclaimer:** High-frequency PWM overrides run the panel emission clock faster than Samsung's factory calibration. Higher frequencies may affect color balance, power draw, or long-term panel behavior. Use at your own risk.

---

## 1. Empirically Verified `0xBD` (`BD[1]`) Frequency Table (`@120Hz`)

Tested live on `DM3_S6E3HAE_AMB681AZ01` (`rev: C`) using `read_mtp` confirmation and high-shutter (`1/4000s`) camera capture (`VID-20261223-WA0006.mp4`, `WA0007.mp4`, `WA0008.mp4`):

| `BD[1]` | Approx. PWM (`@120Hz`) | Status | Notes |
| :--- | :--- | :--- | :--- |
| `0x0B` (bit `0x20` = 0) | — | **Blocked** | Screen goes blank (bit `0x20` must remain set) |
| `0x20` | `~120Hz` | **Blocked** | Slower than stock (verified at low brightness) |
| `0x21` | `240Hz` | Stock | Factory default (`e3 21 01 03 03`) |
| `0x23` | `~480Hz` | Safe | Matches S24 Ultra native base rate |
| `0x24` | `~600Hz` | Safe | Smooth intermediate step |
| `0x27` | `~720Hz` | Safe | Clean 3× band rate (`WA0007.mp4`) |
| `0x28` | `~850Hz` | Safe | Clean ~3.6× band rate |
| `0x29` | `~960Hz` | High | Clean 4× band rate |
| `0x2A` | `~1040Hz` | High | Clean ~4.3× band rate |
| `0x2B` | `~1200Hz` | Max | Highest working step (~4.9×) |
| `0x2C`–`0x2F` | — | **Blocked** | Display blanks immediately (hardware ceiling) |

### Why V2 Adds `Manual AOR` (`0x98[0x19F..0x1A2]`)

Raising `BD[1]` multiplies the number of emission off-pulses per frame while Samsung's stock `AOR` (`0x01F8` = `504` lines @ `120HS`, ~16% off-time per pulse) stays fixed. Above `~960Hz`, pulses overlap and dim the screen until `0x2C` blanks it completely.

Kernel V2 adds **atomic voltage-free `Manual AOR`** with a hard safety floor so total on-time never exceeds factory limits (`<= 84%` ON / `>= 16%` OFF):

| `BD[1]` | Mode | `safe_min` `AOR` (lines) | Hex |
| :--- | :--- | :--- | :--- |
| `0x23` | `480Hz` | `256` | `0x0100` |
| `0x24` | `600Hz` | `224` | `0x00E0` |
| `0x25`–`0x26` | `720Hz` | `192` | `0x00C0` |
| `0x27` | `720Hz` | `176` | `0x00B0` |
| `0x28` | `850Hz` | `148` | `0x0094` |
| `0x29` | `960Hz` | `132` | `0x0084` |
| `0x2A` | `1040Hz` | `124` | `0x007C` |
| `0x2B` | `1200Hz` | `112` | `0x0070` |

> Values below `safe_min` (or below absolute floor `0x0060`) are automatically clamped. Changing `VRR` or brightness automatically re-applies active `0xBD` and `Manual AOR` overrides.

---

## 2. Sysfs Controls (Runtime, Root / ROM UI)

All nodes live under `/sys/class/lcd/panel/`:

- `dc_dimming`: `0` (off) / `1` (Hybrid DC Dimming using Qcom SDE hardware `dim_layer`)
- `dc_dimming_threshold`: hardware clamp knee (`2`–`255`, default `73` ≈ `99 nits`)
- `pwm_freq_mode`:
  - Presets: `stock` / `off` / `reset` / `0` / `240`, `1` / `480`, `2` / `720`, `3` / `850`, `4` / `960`, `5` / `1040`, `6` / `1200`
- `pwm_aor`:
  - `off` / `stock` / `reset` / `0` — restore Samsung stock `AOR`
  - `auto` / `safe` — auto-apply the clamped `safe_min` for the active `BD[1]`
  - `<lines>` (decimal or `0x` hex) — manual `AOR` lines, clamped to `[safe_min, 504]`
- `pwm_bd_cmd`:
  - `reset` / `stock` / `off` or 5 hex bytes (`BD[0]..BD[4]`). Enforces `BD[0]` in `{0xE1, 0xE3}`, bit `0x20` set, and `BD[1]` in `0x21..0x2B`.

### Quick Test (Root Shell)

```sh
# 1. Recommended balanced daily profile (960Hz + safe AOR + Hybrid DC)
echo 1 > /sys/class/lcd/panel/dc_dimming
echo 960 > /sys/class/lcd/panel/pwm_freq_mode
echo safe > /sys/class/lcd/panel/pwm_aor
settings put system min_refresh_rate 120.0

# 2. Verify live DDIC registers
echo "BD 0 16" > /sys/class/lcd/panel/read_mtp && cat /sys/class/lcd/panel/read_mtp
echo "98 415 6" > /sys/class/lcd/panel/read_mtp && cat /sys/class/lcd/panel/read_mtp

# 3. Revert everything to stock
echo off > /sys/class/lcd/panel/pwm_aor
echo stock > /sys/class/lcd/panel/pwm_freq_mode
echo 0 > /sys/class/lcd/panel/dc_dimming
```

### Boot Persistence Script (KernelSU / Magisk `service.d`)

Save to `/data/adb/service.d/99-s23u-pwm.sh` and `chmod +x`:

```sh
#!/system/bin/sh
# Wait until boot finishes and display panel is awake
until [ "$(getprop sys.boot_completed)" = "1" ]; do sleep 2; done
sleep 3

# Optional: lock 120Hz for uniform PWM cadence
settings put system min_refresh_rate 120.0

# Enable Hybrid DC Dimming + High-Frequency PWM + Safe Manual AOR
echo 1 > /sys/class/lcd/panel/dc_dimming
echo 73 > /sys/class/lcd/panel/dc_dimming_threshold
echo 960 > /sys/class/lcd/panel/pwm_freq_mode
echo safe > /sys/class/lcd/panel/pwm_aor
```

---

## 3. ملخص الاستخدام السريع (العربية)

- تبدأ جميع الميزات **مطفأة افتراضياً** عند الإقلاع لضمان الأمان الكامل.
- يفرض الكرنيل تلقائياً قيود أمان تمنع لمس فولتيات الشاشة (`ELVDD`/`ELVSS`/`VGH`/`VGL`) وتمنع القيم التي تطفي الشاشة (`0x2C..0x2F` أو `0x20`) وتمنع تجاوز نسبة إضاءة المصنع (`<= 84%`).
- لتفعيل الوضع الموصى به يومياً (`960Hz` مع تنحيف نبضة `Manual AOR` الآمن و `Hybrid DC Dimming`):

```sh
echo 1 > /sys/class/lcd/panel/dc_dimming
echo 960 > /sys/class/lcd/panel/pwm_freq_mode
echo safe > /sys/class/lcd/panel/pwm_aor
settings put system min_refresh_rate 120.0
```

- للتحقق من تطبيق الأوامر فعلياً داخل الشاشة، اقرأ السجلات عبر `read_mtp` ثم صوّر الشاشة بكاميرا ثانية على شتر `1/4000s`.
- للرجوع للوضع الأصلي في أي لحظة:

```sh
echo off > /sys/class/lcd/panel/pwm_aor
echo stock > /sys/class/lcd/panel/pwm_freq_mode
echo 0 > /sys/class/lcd/panel/dc_dimming
```

---

## 4. KernelSU WebUI Module (`s23u_pwm_control`)

A zero-mount (`skip_mount`), APK-free **KernelSU / APatch WebUI** module is included under `modules/s23u_pwm_control/` so you can switch modes cleanly without touching root apps or mounting any files:

- **SUSFS & root-detector safe:** Uses `skip_mount` (zero OverlayFS/bind mounts), no Zygisk, no extra APK, and exits immediately after applying on boot.
- **96Hz / 120Hz aware:** Automatically displays real effective PWM (`×0.8` when on `96Hz`) and scales `Safe Manual AOR` lines (`×1.25`, capped at `504`) so `96Hz` battery-saving mode stays strictly within factory `96HS` duty-cycle limits.
- **Live `read_mtp` readout:** Verifies `0xBD` and `0x98[0x19F]` directly inside the panel DDIC.
- **Bilingual UI:** Arabic (RTL) and English switcher included offline.

Install the packaged `s23u_pwm_control-v1.0.0.zip` in **KernelSU Next / APatch**, then open **Modules → S23 Ultra PWM & Hybrid DC Control → Open WebUI**.

---

## 5. Credits

- **DevriesL** — original Samsung Hybrid DC Dimming (`SDE` dim layer) concept
- **renoxtv** — SM8550 (`s23vendor`) port reference
- **updateing** — Pixel 8 Pro (`hk3`) `0xBD` PWM research inspiration
- **GoRhanHee** — SM8550 universal kernel base
