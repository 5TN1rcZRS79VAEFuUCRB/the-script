// overlay-scale.so: make Steam's in-game overlay follow the display scale without touching
// Steam's files (Steam refuses to start games when its signed overlay library is changed).
//
// Preloaded next to Steam's gameoverlayrenderer.so. At load it finds, in that library's code in
// memory, the constructor that starts the overlay's scale at 0 ("don't scale"), and changes that
// starting value to the display scale. Steam's overlay process means to send the scale itself, but
// the message is either lost or (on Plasma) can carry the wrong scale, so the code that takes it in
// is switched off as well. Does nothing in processes without the overlay library.
//
// Scale: $OVERLAY_SCALE if set, else the largest "scale" in ~/.config/kwinoutputconfig.json.
#define _GNU_SOURCE
#include <link.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <unistd.h>

static float display_scale(void) {
	const char *env = getenv("OVERLAY_SCALE");
	if (env && *env) return strtof(env, NULL);
	const char *home = getenv("HOME");
	char path[4096], line[1024];
	if (!home) return 1;
	snprintf(path, sizeof path, "%s/.config/kwinoutputconfig.json", home);
	FILE *f = fopen(path, "r");
	if (!f) return 1;
	float best = 1;
	while (fgets(line, sizeof line, f)) {
		char *s = strstr(line, "\"scale\":");
		if (s) { float v = strtof(s + 8, NULL); if (v > best) best = v; }
	}
	fclose(f);
	return best;
}

// "movabs $0xffffffff00000000,%rax" then, within 0x80 bytes, "movl $0x40000000,X(%reg)" and
// "mov %rax,X+0xc(%reg)" with reg rdi or rbx. The low half of rax is the scale field's start value.
// *field gets X+0xc, where the scale lives in the object.
static uint8_t *find(uint8_t *p, size_t n, uint32_t *field) {
	uint8_t *hit = NULL;
	for (size_t i = 0; i + 10 <= n; i++) {
		if (p[i] != 0x48 || p[i + 1] != 0xb8 || memcmp(p + i + 6, "\xff\xff\xff\xff", 4)) continue;
		for (size_t j = i + 10; j + 17 <= n && j < i + 0x80; j++) {
			uint8_t r = p[j + 1];
			if (p[j] != 0xc7 || (r != 0x87 && r != 0x83) || memcmp(p + j + 6, "\x00\x00\x00\x40", 4)) continue;
			if (p[j + 10] != 0x48 || p[j + 11] != 0x89 || p[j + 12] != r) continue;
			uint32_t a, b;
			memcpy(&a, p + j + 2, 4);
			memcpy(&b, p + j + 13, 4);
			if (b != a + 0xc) continue;
			if (hit) return NULL;  // more than one: not the code this was written for
			hit = p + i + 2;
			*field = b;
			break;
		}
	}
	return hit;
}

// Where the scale message is stored: "movss Y(%rbp),%xmm0; movss %xmm0,field(%rbx)". Returns the
// second instruction, 8 bytes long.
static uint8_t *find_store(uint8_t *p, size_t n, uint32_t field) {
	uint8_t *hit = NULL;
	for (size_t i = 0; i + 16 <= n; i++) {
		if (memcmp(p + i, "\xf3\x0f\x10\x85", 4) || memcmp(p + i + 8, "\xf3\x0f\x11\x83", 4)) continue;
		if (memcmp(p + i + 12, &field, 4)) continue;
		if (hit) return NULL;
		hit = p + i + 8;
	}
	return hit;
}

static int patch(uint8_t *at, const void *bytes, size_t n) {
	long page = sysconf(_SC_PAGESIZE);
	uintptr_t start = (uintptr_t)at & ~(uintptr_t)(page - 1);
	size_t span = ((uintptr_t)at + n - start + page - 1) & ~(size_t)(page - 1);
	if (mprotect((void *)start, span, PROT_READ | PROT_WRITE | PROT_EXEC)) return 0;
	memcpy(at, bytes, n);
	mprotect((void *)start, span, PROT_READ | PROT_EXEC);
	return 1;
}

static int each(struct dl_phdr_info *info, size_t size, void *data) {
	(void)size;
	const char *name = info->dlpi_name;
	size_t len = strlen(name);
	if (len < 22 || strcmp(name + len - 22, "gameoverlayrenderer.so")) return 0;
	for (int k = 0; k < info->dlpi_phnum; k++) {
		const ElfW(Phdr) *ph = &info->dlpi_phdr[k];
		if (ph->p_type != PT_LOAD || !(ph->p_flags & PF_X)) continue;
		uint8_t *code = (uint8_t *)(info->dlpi_addr + ph->p_vaddr);
		uint32_t field;
		uint8_t *at = find(code, ph->p_memsz, &field);
		if (!at) continue;
		float scale = *(float *)data;
		uint8_t *store = find_store(code, ph->p_memsz, field);
		if (!patch(at, &scale, 4)) return 1;
		int kept = store && patch(store, "\x0f\x1f\x84\x00\x00\x00\x00\x00", 8);  // one 8-byte nop
		if (getenv("OVERLAY_SCALE_DEBUG"))
			fprintf(stderr, "overlay-scale: %s scale %g%s\n", name, scale, kept ? ", message ignored" : "");
		return 1;
	}
	return 0;
}

__attribute__((constructor)) static void init(void) {
	float scale = display_scale();
	if (scale == 1) return;
	dl_iterate_phdr(each, &scale);
}
