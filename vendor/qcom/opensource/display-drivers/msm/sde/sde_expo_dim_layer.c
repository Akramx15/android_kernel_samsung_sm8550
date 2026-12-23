// SPDX-License-Identifier: GPL-2.0-only
/*
 * Exposure dim layer state for Hybrid DC Dimming on SM8550.
 *
 * Uses lock-free atomics so Samsung's backlight update path never calls
 * crtc->funcs->atomic_set_property() outside an atomic commit.
 */

#include <linux/atomic.h>
#include <linux/kernel.h>
#include <linux/moduleparam.h>
#include "sde_expo_dim_layer.h"

struct expo_lut_entry {
	int bl;
	int alpha;
};

/*
 * Gamma-2.2 compensation LUT calibrated for DM3_S6E3HAE_AMB681AZ01
 * (bl_level 0..73 maps roughly to 1..99 nits).
 */
static const struct expo_lut_entry expo_alpha_lut[] = {
	{ 0,  0xD8 },
	{ 1,  0xD8 },
	{ 2,  0xD4 },
	{ 4,  0xCB },
	{ 6,  0xBD },
	{ 10, 0xAE },
	{ 15, 0x96 },
	{ 20, 0x87 },
	{ 30, 0x66 },
	{ 40, 0x4B },
	{ 50, 0x32 },
	{ 60, 0x1C },
	{ 68, 0x0A },
	{ 73, 0x00 },
};

static atomic_t expo_dc_dimming_en = ATOMIC_INIT(0);
static atomic_t expo_dc_threshold = ATOMIC_INIT(EXPO_DEFAULT_THRESHOLD);
static atomic_t expo_dim_alpha = ATOMIC_INIT(0);

static int expo_lookup_alpha(int level, int threshold)
{
	int scaled_bl;
	size_t i;
	size_t count = ARRAY_SIZE(expo_alpha_lut);
	int alpha;

	if (threshold <= 0)
		return 0;

	scaled_bl = (level * EXPO_DEFAULT_THRESHOLD) / threshold;
	scaled_bl = clamp(scaled_bl, 0, EXPO_DEFAULT_THRESHOLD);

	if (scaled_bl <= expo_alpha_lut[0].bl)
		return clamp(expo_alpha_lut[0].alpha, 0, EXPO_MAX_ALPHA);

	for (i = 1; i < count; i++) {
		if (scaled_bl <= expo_alpha_lut[i].bl) {
			int xa = expo_alpha_lut[i - 1].bl;
			int xb = expo_alpha_lut[i].bl;
			int ya = expo_alpha_lut[i - 1].alpha;
			int yb = expo_alpha_lut[i].alpha;

			alpha = ya + ((yb - ya) * (scaled_bl - xa)) / (xb - xa);
			return clamp(alpha, 0, EXPO_MAX_ALPHA);
		}
	}

	return 0;
}

bool expo_get_dc_dimming(void)
{
	return atomic_read(&expo_dc_dimming_en) != 0;
}

void expo_set_dc_dimming(bool enable)
{
	atomic_set(&expo_dc_dimming_en, enable ? 1 : 0);
	if (!enable)
		atomic_set(&expo_dim_alpha, 0);
}

int expo_get_dc_threshold(void)
{
	return atomic_read(&expo_dc_threshold);
}

void expo_set_dc_threshold(int threshold)
{
	atomic_set(&expo_dc_threshold,
		   clamp(threshold, EXPO_MIN_THRESHOLD, EXPO_MAX_THRESHOLD));
}

int expo_get_dim_alpha(void)
{
	return atomic_read(&expo_dim_alpha);
}

void expo_reset_dim_alpha(void)
{
	atomic_set(&expo_dim_alpha, 0);
}

int expo_map_dim_level(int level)
{
	int threshold;
	int alpha;

	if (!expo_get_dc_dimming() || level <= 0) {
		atomic_set(&expo_dim_alpha, 0);
		return level;
	}

	threshold = expo_get_dc_threshold();
	if (level >= threshold) {
		atomic_set(&expo_dim_alpha, 0);
		return level;
	}

	alpha = expo_lookup_alpha(level, threshold);
	atomic_set(&expo_dim_alpha, alpha);
	return threshold;
}
