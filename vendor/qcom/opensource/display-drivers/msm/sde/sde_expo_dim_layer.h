/* SPDX-License-Identifier: GPL-2.0-only */
/*
 * Exposure dim layer control for Hybrid DC Dimming on SM8550.
 *
 * Calibrated to DM3_S6E3HAE_AMB681AZ01 (Galaxy S23 Ultra):
 *   bl_level 73 = 99 nits (AOR knee: 0x01F8 @ 120HS, 0x0276 @ 96HS).
 */

#ifndef SDE_EXPO_DIM_LAYER_H
#define SDE_EXPO_DIM_LAYER_H

#include <linux/types.h>

#define EXPO_DEFAULT_THRESHOLD	73
#define EXPO_MIN_THRESHOLD	2
#define EXPO_MAX_THRESHOLD	255
#define EXPO_MAX_ALPHA		0xD8

#define SS_PWM_BD1_MIN		0x21
#define SS_PWM_BD1_MAX		0x2B
#define SS_PWM_AOR_STOCK_120HS	0x01F8
#define SS_PWM_AOR_STOCK_96HS	0x0276
#define SS_PWM_AOR_ABS_MIN	0x0060

struct samsung_display_driver_data;
struct ss_cmd_set;

bool expo_get_dc_dimming(void);
void expo_set_dc_dimming(bool enable);
int expo_get_dc_threshold(void);
void expo_set_dc_threshold(int threshold);
int expo_get_dim_alpha(void);
void expo_reset_dim_alpha(void);
int expo_map_dim_level(int level);

void ss_pwm_patch_cmd_set(struct samsung_display_driver_data *vdd,
			  struct ss_cmd_set *set);
u64 ss_pwm_get_te_gate_ns(struct samsung_display_driver_data *vdd);
void ss_pwm_on_panel_wake(struct samsung_display_driver_data *vdd);
void ss_pwm_on_panel_off(void);
void ss_pwm_reset_override(struct samsung_display_driver_data *vdd);
int ss_pwm_set_bd_cmd(struct samsung_display_driver_data *vdd,
		      const u8 bytes[5], bool active);
int ss_pwm_set_freq_mode(struct samsung_display_driver_data *vdd, int hz);
int ss_pwm_set_aor_override(struct samsung_display_driver_data *vdd,
			    int aor_lines, bool auto_safe);
int ss_pwm_get_safe_min_aor_rr(u8 bd1, int cur_rr);
int ss_pwm_get_safe_min_aor(u8 bd1);
void ss_pwm_get_state(bool *bd_active, u8 bd_bytes[5],
		      bool *aor_active, bool *aor_auto_safe,
		      int *aor_lines, int *freq_hz);

#endif /* SDE_EXPO_DIM_LAYER_H */
