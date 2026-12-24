#pragma once
#include <stddef.h>
#include <stdint.h>

/// The memory-hard middle of scrypt (RFC 7914) on `p` blocks of 128 * r bytes; false when the phone has no room for it.
_Bool scrypt_mix(uint8_t *blocks, uint32_t n, uint32_t r, uint32_t p);
