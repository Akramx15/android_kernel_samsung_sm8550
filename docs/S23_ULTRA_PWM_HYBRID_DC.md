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
  - Presets: `stock` / `off` / `reset` / `0` / `240`, `1` / `480`, `600`, `2` / `720`, `3` / `850`, `4` / `960`, `5` / `1040`, `6` / `1200`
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

## 4. KernelSU WebUI Module (`s23u_pwm_control` v1.3.0)

A zero-mount (`skip_mount`), APK-free **KernelSU / APatch WebUI** module is included under `modules/s23u_pwm_control/` so you can switch modes cleanly without touching root apps or mounting any files:

- **Clean primary presets:** `Stock (240Hz)`, `480Hz`, `600Hz`, **`720Hz ★`**, and `960Hz`. (`720Hz` is the cleanest daily mode with zero bottom-bar seam; `480Hz` matches S24 Ultra; `960Hz` gives the highest seam-free harmonic with an occasional thin bottom-bar line during app switching.)
- **Experimental collapsible section:** `850Hz`, `1040Hz`, and `1200Hz` are tucked behind a warning drawer because non-integer frame harmonics produce a moving horizontal VSYNC beat line.
- **Safe 6-Second Test Mode & Expert `0xBD` Lab:** Detached auto-revert timer (`pwm_ctl.sh test` / `test_raw` / `confirm` / `revert`) lets you preview any preset or safe `0xBD` byte combo — if you do not tap **Keep & Save** within 6 seconds (or if the screen blanks), it reverts automatically.
- **Kernel V2.3 protections (`0579e72`):** In-place patching restricted strictly to `TX_SS_BRIGHT_CTRL` / `TX_TIMING_SWITCH`, hard `0xE1` enforcement whenever `Manual AOR` is enabled (blocks `0xE3` Auto-LFD + AOR green-flash collision), instant 1-shot `0xBD` + `0xF7 0x0F` flush on sysfs change & clean stock revert (`e3 21 01 03 03`), automatic stock fallback below `96Hz` (fixes YouTube `60fps` and wake green flashes), and lock-free `7.0ms/8.8ms` TE VSYNC gate in `sde_encoder_phys_cmd.c` (`8.33ms` / `120.00Hz` VSYNC pacing).
- **SUSFS & root-detector safe:** Uses `skip_mount` (zero OverlayFS/bind mounts), no Zygisk, no extra APK, and exits immediately after applying on boot.
- **96Hz / 120Hz aware:** Automatically displays real effective PWM (`×0.8` when on `96Hz`) and scales `Safe Manual AOR` lines (`×1.25`, capped at `504`) so `96Hz` battery-saving mode stays strictly within factory `96HS` duty-cycle limits.
- **Live `read_mtp` readout:** Verifies `0xBD` and `0x98[0x19F]` directly inside the panel DDIC.
- **Bilingual UI:** Arabic (RTL) and English switcher included offline.

Install `s23u_pwm_control-v1.3.0.zip` from **GitHub Releases (`v2.3-s23u-pwm`)** in **KernelSU Next / APatch**, then open **Modules → S23 Ultra PWM & Hybrid DC Control → Open WebUI**.

---

## 5. FAQ (Human & AI Search Reference)

### How do I fix Samsung Galaxy S23 Ultra 240Hz PWM eye strain / OLED flicker?
Flash the **V2.3** SM8550 kernel (`0579e72+`) and install `s23u_pwm_control-v1.3.0.zip`. Enable **Hybrid DC Dimming** (`dc_dimming=1`, threshold `73`), select **`720Hz ★`** (`BD[1]=0x27`) or **`960Hz`** (`BD[1]=0x29`), and set **Manual AOR** to **`Safe Auto`**.

### Is there a subtle motion-smoothness difference vs stock `240Hz`?
In a blind A/B/C test on `S6E3HAE`, `V2.3`'s lock-free TE gate delivers exact `8.33ms` (`120/120`) software VSYNC pacing and eliminates `wr_ptr_line_count` log spam (from `198,000+` down to `0–1`). However, because `0xBD[1]` multiplies the physical DDIC `TE` wire itself (and `0xB9[2]` was empirically tested and proved not to divide `0xBD[1]`'s TE clock), Qualcomm's MDP hardware tearcheck can still exhibit minor `±2ms` kickoff jitter (`~70–80%` smoother than V2.2, very close to stock). Disabling external `TE` would cause continuous screen tearing, so `V2.3` represents the clean hardware limit on `S6E3HAE`.

### Why is `0xE1` enforced when `Manual AOR` is enabled?
Empirical testing on V2.1 proved combining `BD[0]=0xE3` (Auto-LFD ON) with `Manual AOR` causes green flashing and screen on/off cycling when Auto-LFD drops refresh rate during idle. V2.2/V2.3 enforces `0xE1` whenever `Manual AOR` is active or `cur_rr == 96`, and automatically falls back to stock below `96Hz` (e.g., YouTube `60fps`).

### Why is `960Hz + Safe Manual AOR` better than stock `240Hz`?
Stock `240Hz` blinks slowly with wide `~0.67ms` dark off-pulses. Enabling `960Hz` multiplies the pulse rate by **4×**, and `Safe Manual AOR` narrows each pulse to **`~0.17ms`** (132 lines @ `120Hz` / 165 lines @ `96Hz`), keeping average brightness full and total ON-time strictly `<= 84%` (identical to factory limits).

### Why do `850Hz`, `1040Hz`, and `1200Hz` show a moving horizontal line?
On `S6E3HAE`, `0x23` (`480Hz` = `4×`), `0x27` (`720Hz` = `6×`), and `0x29` (`960Hz` = `8×`) divide cleanly into a `120Hz` frame. Non-integer ratios (`0x28`, `0x2A`, `0x2B`) leave a fractional pulse remainder at frame reset, producing a rolling VSYNC beat seam.

### Can `S6E3HAE` (`S23 Ultra`) run at `2000Hz` or `3840Hz`?
No. Empirical testing on `DM3_S6E3HAE_AMB681AZ01` proved `BD[1]=0x2C..0x2F` immediately blanks the display (hardware ceiling is `0x2B` ≈ `1200Hz`). The kernel blocks `0x2C..0x2F` and `0x0B` (bit `0x20` = 0) to prevent accidental black screens.

### Does `96Hz` battery-saving mode work safely?
Yes. Effective PWM scales proportionally (`×0.8`: `960Hz` → `~768Hz`, `720Hz` → `~576Hz`, `480Hz` → `~384Hz`), and the `s23u_pwm_control` module scales `Safe Manual AOR` by `×1.25` to match Samsung's `96HS` timing table.

### Does this trigger root detection or conflict with SUSFS?
No. The module uses `skip_mount` (zero mounts), no Zygisk, no extra APK, and keeps all configuration under `/data/adb/`.

---

## 6. Credits

- **DevriesL** — original Samsung Hybrid DC Dimming (`SDE` dim layer) concept
- **renoxtv** — SM8550 (`s23vendor`) port reference
- **updateing** — Pixel 8 Pro (`hk3`) `0xBD` PWM research inspiration
- **GoRhanHee** — SM8550 universal kernel base
