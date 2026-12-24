#include "Scrypt.h"
#include <stdlib.h>
#include <string.h>

static inline uint32_t turn(uint32_t v, int n) { return v << n | v >> (32 - n); }

static void salsa(uint32_t s[16]) {
    uint32_t z[16];
    memcpy(z, s, 64);
#define Q(a, b, c, d) z[b] ^= turn(z[a] + z[d], 7); z[c] ^= turn(z[b] + z[a], 9); z[d] ^= turn(z[c] + z[b], 13); z[a] ^= turn(z[d] + z[c], 18);
    for (int i = 0; i < 4; i++) {
        Q(0, 4, 8, 12) Q(5, 9, 13, 1) Q(10, 14, 2, 6) Q(15, 3, 7, 11)
        Q(0, 1, 2, 3) Q(5, 6, 7, 4) Q(10, 11, 8, 9) Q(15, 12, 13, 14)
    }
    for (int i = 0; i < 16; i++) s[i] += z[i];
}

static void mix(uint32_t *x, uint32_t *y, uint32_t r) {
    uint32_t s[16];
    memcpy(s, x + 32 * r - 16, 64);
    for (uint32_t i = 0; i < 2 * r; i++) {
        for (int j = 0; j < 16; j++) s[j] ^= x[i * 16 + j];
        salsa(s);
        memcpy(y + (i / 2 + (i % 2 ? r : 0)) * 16, s, 64);
    }
    memcpy(x, y, 128 * r);
}

_Bool scrypt_mix(uint8_t *blocks, uint32_t n, uint32_t r, uint32_t p) {
    size_t size = 128 * (size_t)r;
    uint32_t *v = malloc(size * n), *x = malloc(size), *y = malloc(size);
    _Bool room = v && x && y;
    for (uint32_t part = 0; room && part < p; part++) {
        // every iPhone is little-endian, like the numbers in the blocks
        memcpy(x, blocks + part * size, size);
        for (uint32_t i = 0; i < n; i++) {
            memcpy(v + i * (size_t)(32 * r), x, size);
            mix(x, y, r);
        }
        for (uint32_t i = 0; i < n; i++) {
            const uint32_t *old = v + (x[32 * r - 16] & (n - 1)) * (size_t)(32 * r);
            for (uint32_t j = 0; j < 32 * r; j++) x[j] ^= old[j];
            mix(x, y, r);
        }
        memcpy(blocks + part * size, x, size);
    }
    free(v); free(x); free(y);
    return room;
}
