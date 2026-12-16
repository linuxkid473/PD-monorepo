// SPDX-License-Identifier: MIT
// dtscan DEVICE [PATTERN...]: finds the flattened device trees inside a partition (Samsung's recovery.img carries
// the stock kernel's, one per board) and prints, for the ones naming this phone, the nodes that look like a touch
// controller, with phandles resolved to node names. Output goes to stdout, a LaunchDaemon points that at the console.
#include <ctype.h>
#include <fcntl.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

static uint32_t be32(const uint8_t *p) { return (uint32_t)p[0] << 24 | p[1] << 16 | p[2] << 8 | p[3]; }

struct dt { const uint8_t *b; uint32_t size, st, sts; };

static const char *dt_str(struct dt *d, uint32_t off) { return (const char *)d->b + d->sts + off; }

// phandle -> node path, from the first pass
#define MAXPH 4096
static uint32_t ph_val[MAXPH];
static char ph_path[MAXPH][160];
static int ph_n;

static const char *ph_name(uint32_t v)
{
	for (int i = 0; i < ph_n; i++)
		if (ph_val[i] == v)
			return ph_path[i];
	return NULL;
}

static int printable(const uint8_t *v, uint32_t n)
{
	if (n == 0 || v[n - 1] != 0)
		return 0;
	for (uint32_t i = 0; i + 1 < n; i++)
		if (v[i] == 0 ? (i == 0 || v[i - 1] == 0) : !isprint(v[i]))
			return 0;
	return 1;
}

static void print_val(const char *name, const uint8_t *v, uint32_t n)
{
	if (n == 0) { printf("\n"); return; }
	if (printable(v, n)) {
		printf(" = \"");
		for (uint32_t i = 0; i < n; i++)
			putchar(v[i] ? v[i] : ' ');
		printf("\"\n");
		return;
	}
	int refprop = strstr(name, "supply") || strstr(name, "pinctrl-") || strstr(name, "parent") || strstr(name, "gpio") || strstr(name, "clocks");
	printf(" = <");
	for (uint32_t i = 0; i + 4 <= n && i < 96; i += 4) {
		uint32_t x = be32(v + i);
		const char *pn = (refprop && (i == 0 || !strstr(name, "gpio"))) ? ph_name(x) : NULL;
		if (pn && x > 0 && x < 0x1000)
			printf("%s0x%x(&%s)", i ? " " : "", x, pn);
		else
			printf("%s0x%x", i ? " " : "", x);
	}
	printf(">\n");
}

static int ci_has(const char *h, const char *n)
{
	size_t nl = strlen(n);
	for (; *h; h++)
		if (strncasecmp(h, n, nl) == 0)
			return 1;
	return 0;
}

// one walk over the structure block. pass 0 collects phandles, pass 1 prints the interesting nodes with their parent
static void walk(struct dt *d, int pass, const char **pats, int npat)
{
	char path[16][64];
	int depth = -1, hit_depth = -1;
	uint32_t o = d->st;
	const uint8_t *b = d->b;
	for (;;) {
		uint32_t t = be32(b + o);
		o += 4;
		if (t == 1) {
			const char *nm = (const char *)b + o;
			o = (o + strlen(nm) + 1 + 3) & ~3u;
			depth++;
			if (depth > 15) return;
			snprintf(path[depth], 64, "%s", nm);
			if (pass == 1 && hit_depth >= 0 && depth > hit_depth) {
				printf("  child");
				for (int i = hit_depth; i <= depth; i++)
					printf("/%s", path[i]);
				printf("\n");
			} else if (pass == 1 && hit_depth < 0) {
				int m = 0;
				for (int i = 0; i < npat; i++)
					if (ci_has(nm, pats[i])) m = 1;
				if (m) {
					printf("  node");
					for (int i = 0; i <= depth; i++)
						printf("/%s", path[i]);
					printf("\n");
					hit_depth = depth;
				}
			}
		} else if (t == 2) {
			if (depth == hit_depth) hit_depth = -1;
			depth--;
			if (depth < -1) return;
		} else if (t == 3) {
			uint32_t len = be32(b + o), noff = be32(b + o + 4);
			const uint8_t *v = b + o + 8;
			const char *pname = dt_str(d, noff);
			o = (o + 8 + len + 3) & ~3u;
			if (pass == 0 && (!strcmp(pname, "phandle") || !strcmp(pname, "linux,phandle")) && len == 4 && ph_n < MAXPH) {
				ph_val[ph_n] = be32(v);
				char *p = ph_path[ph_n];
				p[0] = 0;
				for (int i = 0; i <= depth && strlen(p) < 90; i++) {
					if (i) strcat(p, "/");
					strncat(p, path[i], 40);
				}
				ph_n++;
			}
			if (pass == 1 && hit_depth >= 0) {
				printf("    %s", pname);
				print_val(pname, v, len);
			}
		} else if (t == 4) {
			continue;
		} else {
			return;
		}
	}
}

// root properties by name, for the match
static int root_prop_has(struct dt *d, const char *want, char *model, size_t msz)
{
	uint32_t o = d->st;
	const uint8_t *b = d->b;
	int depth = -1, found = 0;
	model[0] = 0;
	for (;;) {
		uint32_t t = be32(b + o);
		o += 4;
		if (t == 1) {
			const char *nm = (const char *)b + o;
			o = (o + strlen(nm) + 1 + 3) & ~3u;
			depth++;
		} else if (t == 2) {
			depth--;
			if (depth < 0) return found;
		} else if (t == 3) {
			uint32_t len = be32(b + o), noff = be32(b + o + 4);
			const uint8_t *v = b + o + 8;
			const char *pn = dt_str(d, noff);
			o = (o + 8 + len + 3) & ~3u;
			if (depth == 0 && (!strcmp(pn, "model") || !strcmp(pn, "compatible"))) {
				char tmp[256];
				uint32_t n = len < 255 ? len : 255;
				for (uint32_t i = 0; i < n; i++) tmp[i] = v[i] ? v[i] : ' ';
				tmp[n] = 0;
				if (!strcmp(pn, "model")) snprintf(model, msz, "%s", tmp);
				if (ci_has(tmp, want)) found = 1;
			}
		} else if (t == 4) {
			continue;
		} else {
			return found;
		}
	}
}

int main(int argc, char **argv)
{
	if (argc < 2) { fprintf(stderr, "usage: dtscan device [pattern...]\n"); return 2; }
	static const char *defpat[] = { "touch", "zinitix", "melfas", "mms", "imagis", "ist3", "ist40", "synaptics", "stm", "fts",
		"focal", "goodix", "cyttsp", "sec_ts", "atmel", "mxt", "himax", "hx8", "novatek", "nt3", "tsp", "ts@", "ts_", "i2c@78b7000", "gpio_keys", "gpio-keys", "tsp" };
	const char **pats = argc > 2 ? (const char **)argv + 2 : defpat;
	int npat = argc > 2 ? argc - 2 : (int)(sizeof defpat / sizeof *defpat);
	int fd = open(argv[1], O_RDONLY);
	if (fd < 0) { perror(argv[1]); return 1; }
	size_t cap = 40u << 20, len = 0;
	uint8_t *buf = malloc(cap);
	if (!buf) return 1;
	for (;;) {
		ssize_t r = read(fd, buf + len, 1 << 20);
		if (r <= 0 || len + (1 << 20) > cap) { if (r > 0) len += r; break; }
		len += r;
	}
	printf("dtscan: read %zu bytes of %s\n", len, argv[1]);
	int blobs = 0, shown = 0;
	for (size_t i = 0; i + 40 < len; i += 4) {
		if (be32(buf + i) != 0xd00dfeed) continue;
		uint32_t tot = be32(buf + i + 4), offst = be32(buf + i + 8), offsts = be32(buf + i + 12), ver = be32(buf + i + 20);
		if (tot < 256 || tot > (8u << 20) || i + tot > len || ver < 16 || ver > 17 || offst >= tot || offsts >= tot) continue;
		struct dt d = { buf + i, tot, offst, offsts };
		blobs++;
		char model[160];
		int mine = root_prop_has(&d, "j250", model, sizeof model) || ci_has(model, "j2") ;
		if (blobs <= 6 || mine)
			printf("dtb #%d at 0x%zx size %u model \"%s\"%s\n", blobs, i, tot, model, mine ? " <- this phone" : "");
		if (mine && shown < 2) {
			ph_n = 0;
			walk(&d, 0, pats, npat);
			walk(&d, 1, pats, npat);
			shown++;
		}
		i += tot - 4;
	}
	printf("dtscan: %d blobs, %d printed\n", blobs, shown);
	return 0;
}
