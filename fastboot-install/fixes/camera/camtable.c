// SPDX-License-Identifier: GPL-2.0-or-later
/*
 * Corrects the camera entries in the Yoga Book YB1-X90F's own ACPI table (DSDT), on the tablet.
 * C version of tools/patch_dsdt_cameras.py from https://github.com/mbicz/yogabook-camera,
 * Copyright (C) 2026 Michal Bicz. See that file for what is wrong in the firmware.
 *
 *   camtable rev  TABLE            print the table's OEM revision (3 = as shipped, 6 = corrected)
 *   camtable fix  STOCK OUT        write the corrected table; refuses anything unexpected
 *   camtable cpio TABLE OUT        wrap a table so that Linux loads it at startup
 */
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static uint8_t a[1 << 20];
static size_t n;

static void die(const char *m) { fprintf(stderr, "camtable: %s\n", m); exit(1); }
static uint32_t le32(size_t o) { return a[o] | a[o + 1] << 8 | a[o + 2] << 16 | (uint32_t)a[o + 3] << 24; }

static void load(const char *f)
{
	FILE *h = fopen(f, "rb");
	if (!h) die("cannot open the table");
	n = fread(a, 1, sizeof(a), h);
	fclose(h);
	if (n < 36 || n == sizeof(a) || memcmp(a, "DSDT", 4) || le32(4) != n) die("not a complete DSDT");
}

/* the only place in [s, e) where the bytes appear */
static size_t one(const void *p, size_t l, size_t s, size_t e)
{
	size_t i, hit = 0, c = 0;
	for (i = s; i < e && i + l <= n; i++)
		if (!memcmp(a + i, p, l)) { hit = i; c++; }
	if (c != 1) die("a pattern was not found exactly once");
	return hit;
}

static void device(const char *name, size_t *s, size_t *e)
{
	size_t o = one(name, 4, 0, n) - 2, len, k;
	while (o > 2 && !(a[o - 2] == 0x5b && a[o - 1] == 0x82)) o--;
	if (o <= 2) die("device not found");
	len = a[o] >> 6 ? a[o] & 0x0f : a[o] & 0x3f;
	for (k = 0; k < (size_t)(a[o] >> 6); k++) len |= (size_t)a[o + 1 + k] << (4 + 8 * k);
	*s = o; *e = o + len;
	if (*e > n) die("device runs past the end");
}

static void set(size_t o, uint8_t old, uint8_t new)
{
	if (a[o] != old) die("unexpected value, not the stock table");
	a[o] = new;
}

static void i2c(size_t s, size_t e, uint8_t from, uint8_t to, int bus)
{
	static const uint8_t h[] = { 0x8e, 0x1e, 0, 1, 0, 1, 2, 0, 0, 1, 6, 0, 0x80, 0x1a, 6, 0 };
	size_t i, o, z; int c = 0;
	for (i = s; i + sizeof(h) + 2 <= e; i++) {
		o = i + sizeof(h);
		if (memcmp(a + i, h, sizeof(h)) || a[o] != from || a[o + 1]) continue;
		a[o] = to; c++;
		if (!bus) continue;
		for (z = o + 2; z < n && a[z]; z++) ;
		set(z - 1, '4', '3');
	}
	if (!c) die("I2C address not found");
}

static void put(const char *f, const void *p, size_t l)
{
	FILE *h = fopen(f, "wb");
	if (!h || fwrite(p, 1, l, h) != l || fclose(h)) die("cannot write");
}

static void fix(const char *out)
{
	static const char old[] = "CDEP\x12\x11\x02I2C7^^\x2eI2C7PMIC", new[] = "_PR0\x12\x11\x03P28WP18W^^^P33W";
	size_t s3, e3, s4, e4, i; uint8_t sum = 0;
	if (le32(24) != 3) die("not the stock table (OEM revision 3)");
	device("CAM3", &s3, &e3); device("CAM4", &s4, &e4);
	i2c(s3, e3, 0x10, 0x36, 0);				/* rear: right address */
	i2c(s4, e4, 0x36, 0x10, 1);				/* front: right address and bus */
	set(one("CsiLanes\0\x0d" "1", 12, s4, e4) + 10, '1', '2');	/* front: two data lanes */
	set(one("RCAM\x01\xa4\x0b\x01\x36", 9, s4, e4) + 4, 1, 0);	/* front: power-down wire is on when high */
	_Static_assert(sizeof(old) == sizeof(new), "length");
	memcpy(a + one(old, sizeof(old) - 1, s3, e3), new, sizeof(new) - 1);	/* rear: power supply */
	a[24] = 6; a[9] = 0;
	for (i = 0; i < n; i++) sum += a[i];
	a[9] = -sum;
	put(out, a, n);
}

static void cpio(const char *out)
{
	static uint8_t b[sizeof(a) + 4096];
	const char *name[] = { "kernel/firmware/acpi/dsdt.aml", "TRAILER!!!" };
	size_t o = 0; int k;
	for (k = 0; k < 2; k++) {
		size_t l = k ? 0 : n, nl = strlen(name[k]) + 1;
		o += sprintf((char *)b + o, "070701%08X%08X%08X%08X%08X%08X%08X%08X%08X%08X%08X%08X%08X",
			     k ? 0 : 1, k ? 0 : 0100644, 0, 0, 1, 0, (unsigned)l, 0, 0, 0, 0, (unsigned)nl, 0);
		memcpy(b + o, name[k], nl); o = (o + nl + 3) & ~3ul;
		memcpy(b + o, a, l); o = (o + l + 3) & ~3ul;
	}
	put(out, b, (o + 511) & ~511ul);
}

int main(int c, char **v)
{
	if (c < 3) die("usage: camtable rev TABLE | fix STOCK OUT | cpio TABLE OUT");
	load(v[2]);
	if (!strcmp(v[1], "rev")) printf("%u\n", le32(24));
	else if (c == 4 && !strcmp(v[1], "fix")) fix(v[3]);
	else if (c == 4 && !strcmp(v[1], "cpio")) cpio(v[3]);
	else die("unknown command");
	return 0;
}
