/* Linear MPP YUV420SP_10BIT is a little-endian stream of 10-bit samples,
 * not an array of uint16_t. P010 stores the value in bits 15..6. */
#pragma once
#include <stdint.h>
#include <stdbool.h>
#include <string.h>
#ifdef __aarch64__
#include <arm_neon.h>
#endif

static inline void unpack_p010(uint16_t *dst, const uint8_t *src, int width)
{
#ifdef __aarch64__
    /* Gather two bytes per sample. Only load 16 bytes if they are in-row. */
    const uint8x16_t indices = {0,1,1,2,2,3,3,4,5,6,6,7,7,8,8,9};
    const int16x8_t shift = {6,4,2,0,6,4,2,0};
    while (width >= 16) {
        uint16x8_t samples = vreinterpretq_u16_u8(vqtbl1q_u8(vld1q_u8(src), indices));
        vst1q_u16(dst, vandq_u16(vshlq_u16(samples, shift), vdupq_n_u16(0xffc0)));
        width -= 8;
        src += 10;
        dst += 8;
    }
#endif
    for (int x = 0; x < width; ++x) {
        int i = x * 10 / 8;
        unsigned v = src[i] | (unsigned)src[i+1] << 8;
        dst[x] = (v >> ((x & 3) * 2) & 1023) << 6;
    }
}

/* Strides are BYTES, including the MPP 2496-byte 1080p Main10 layout.
 * Validate both planes before the first write. Allow decoder padding (1088
 * lines on a 1080-line VA surface) but never use it to change VA pitches. */
static bool copy420(uint8_t *dst, size_t capacity, int pitch, int rows,
                    const uint8_t *src, size_t size, int stride, int lines,
                    int width, int height, bool ten)
{
    if (!dst || !src || width <= 0 || width > 4096 || height <= 0 || height > 2304 ||
        stride <= 0 || pitch <= 0 || lines < height || rows < height ||
        ((width | height | pitch | rows | lines) & 1)) return false;
    size_t input = ten ? (width * 10 + 7) / 8 : width;
    size_t output = ten ? width * 2 : width;
    if (input > (size_t)stride || output > (size_t)pitch ||
        ((size_t)lines + height/2 - 1) * stride + input > size ||
        ((size_t)rows + height/2 - 1) * pitch + output > capacity) return false;
    for (int plane = 0; plane < 2; plane++) {
        const uint8_t *in = src + (size_t)plane * lines * stride;
        uint8_t *out = dst + (size_t)plane * rows * pitch;
        for (int r = 0; r < (height >> plane); r++) {
            if (ten) unpack_p010((uint16_t *)(out + (size_t)r * pitch), in + (size_t)r * stride, width);
            else memcpy(out + (size_t)r * pitch, in + (size_t)r * stride, width);
        }
    }
    return true;
}
