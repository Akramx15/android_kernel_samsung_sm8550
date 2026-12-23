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

bool expo_get_dc_dimming(void);
void expo_set_dc_dimming(bool enable);
int expo_get_dc_threshold(void);
void expo_set_dc_threshold(int threshold);
int expo_get_dim_alpha(void);
void expo_reset_dim_alpha(void);
int expo_map_dim_level(int level);

#endif /* SDE_EXPO_DIM_LAYER_H */
