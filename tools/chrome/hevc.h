/* SPDX-License-Identifier: LGPL-2.1-or-later
 * Chrome submits parsed HEVC metadata and one raw VCL NAL per slice.
 * Recreate the in-band syntax needed by MPP, not container metadata (Chrome
 * handles crop, colour, timestamps and picture reordering). See H.265 7.3. */
#pragma once
#include <va/va.h>
#include <stdint.h>
#include <stdbool.h>
#include <string.h>

typedef struct {
    uint8_t rbsp[4096];
    size_t pos;
    bool failed;
} HBits;

static void hbits(HBits *w, unsigned n, uint32_t value) {
    if (n > 32 || w->pos > sizeof(w->rbsp)*8 - n || (n < 32 && (value >> n))) {
        w->failed = true;
        return;
    }
    while (n--) {
        if (!(w->pos & 7)) w->rbsp[w->pos/8] = 0;
        w->rbsp[w->pos/8] |= ((value >> n) & 1) << (7 - (w->pos & 7));
        ++w->pos;
    }
}
static void hue(HBits *w, unsigned value) {
    if (value >= INT32_MAX) { w->failed = true; return; }
    unsigned zeros = 31 - __builtin_clz(value + 1);
    hbits(w, zeros, 0);
    hbits(w, zeros + 1, value + 1);
}
static void hse(HBits *w, int v) { hue(w, v > 0 ? 2*v-1 : -2*v); }

static bool hnal(HBits *w, unsigned type, uint8_t *out, size_t cap, size_t *used) {
    hbits(w, 1, 1);
    hbits(w, (8 - w->pos % 8) % 8, 0);
    if (w->failed || *used > cap || cap - *used < 6) return false;
    const uint8_t start[] = {0,0,0,1,type << 1,1};
    memcpy(out+*used, start, 6);
    *used += 6;
    unsigned zeros = 0;
    for (size_t i=0; i<w->pos/8; ++i) {
        uint8_t b = w->rbsp[i];
        if (zeros == 2 && b <= 3) {
            if (*used == cap) return false;
            out[(*used)++] = 3;
            zeros = 0;
        }
        if (*used == cap) return false;
        out[(*used)++] = b;
        zeros = b ? 0 : zeros+1;
    }
    w->pos = 0;
    return true;
}

/* The PPS id immediately follows the first-slice and optional IRAP flags.
 * At most 15 bits, starting with a 1: no emulation-prevention byte here. */
static int hpps_id(const uint8_t *s, size_t n) {
    if (!s || n < 4 || (s[0] & 0x81) || !(s[1]&7) || (s[1]>>3) || !(s[2]&128)) return -1;
    unsigned nut = s[0] >> 1;
    if (nut > 31) return -1;
    unsigned bits = (s[2] << 8) | s[3], i = nut >= 16 && nut <= 23 ? 14 : 15;
    unsigned z = 0;
    while (z <= 6 && !(bits & (1u << (i-1-z)))) ++z;
    if (z > 6) return -1;
    unsigned id = ((bits >> (i-1-2*z)) & ((2u<<z)-1))-1;
    return id < 64 ? (int)id : -1;
}

static void hprofile(HBits *w, unsigned profile) {
    hbits(w,8,profile);
    hbits(w,32,1u << (31-profile));
    hbits(w,8,0x90); /* progressive, frame only */
    hbits(w,32,0); hbits(w,8,0);
    hbits(w,8,153); /* level 5.1 */
}
static void hordering(HBits *w, unsigned dpb) {
    hbits(w,1,0); hue(w,dpb); hue(w,0); hue(w,0);
}

/* VA gives raster-order matrices, whereas HEVC encodes diagonal scans. */
static void hscaling(HBits *w, const VAIQMatrixBufferHEVC *iq) {
    for (unsigned size=0; size<4; ++size) {
        unsigned side = size ? 8 : 4;
        for (unsigned m=0; m<(size==3 ? 2u : 6u); ++m) {
            const uint8_t *a = size==0 ? iq->ScalingList4x4[m] : size==1 ? iq->ScalingList8x8[m] :
                               size==2 ? iq->ScalingList16x16[m] : iq->ScalingList32x32[m];
            hbits(w,1,1);
            int last = 8;
            if (size >= 2) {
                last = size==2 ? iq->ScalingListDC16x16[m] : iq->ScalingListDC32x32[m];
                if (!last) { w->failed = true; return; }
                hse(w,last-8);
            }
            for (unsigned sum=0; sum<2*side-1; ++sum) {
                for (unsigned x=0; x<side && x<=sum; ++x) {
                    unsigned y=sum-x;
                    if (y>=side) continue;
                    int next = a[y*side+x];
                    hse(w,((next-last+128)&255)-128);
                    last=next;
                }
            }
        }
    }
}

static size_t chrome_ps(const VAPictureParameterBufferHEVC *p, const VAIQMatrixBufferHEVC *iq,
                        int pid, uint8_t *out, size_t cap) {
    if (!p || !out || pid < 0 || pid > 63) return 0;
    const __typeof__(p->pic_fields.bits) f = p->pic_fields.bits;
    const __typeof__(p->slice_parsing_fields.bits) g = p->slice_parsing_fields.bits;
    if (!p->pic_width_in_luma_samples || !p->pic_height_in_luma_samples ||
        p->pic_width_in_luma_samples>4096 || p->pic_height_in_luma_samples>2304 ||
        f.chroma_format_idc != 1 || f.separate_colour_plane_flag ||
        (p->bit_depth_luma_minus8 != 0 && p->bit_depth_luma_minus8 != 2) ||
        p->bit_depth_chroma_minus8 != p->bit_depth_luma_minus8 ||
        p->sps_max_dec_pic_buffering_minus1>15 || p->log2_max_pic_order_cnt_lsb_minus4>12 ||
        p->num_tile_columns_minus1>19 || p->num_tile_rows_minus1>21 ||
        (f.scaling_list_enabled_flag && !iq) ||
        p->num_short_term_ref_pic_sets || p->num_long_term_ref_pic_sps) return 0;
    HBits bits = { .pos=0 }, *w=&bits;
    size_t used=0;
    unsigned profile = p->bit_depth_luma_minus8 ? 2 : 1;
#define B(x) hbits(w,1,(x))
#define U(x) hue(w,(x))
#define S(x) hse(w,(x))
    /* VPS 0: one layer, one temporal sublayer, no timing metadata. */
    hbits(w,16,0x0c01); hbits(w,16,0xffff);
    hprofile(w,profile); hordering(w,p->sps_max_dec_pic_buffering_minus1);
    hbits(w,6,0); U(0); B(0); B(0);
    if (!hnal(w,32,out,cap,&used)) return 0;
    /* SPS 0 */
    hbits(w,8,1); hprofile(w,profile); U(0); U(f.chroma_format_idc);
    U(p->pic_width_in_luma_samples); U(p->pic_height_in_luma_samples); B(0);
    U(p->bit_depth_luma_minus8); U(p->bit_depth_chroma_minus8);
    U(p->log2_max_pic_order_cnt_lsb_minus4); hordering(w,p->sps_max_dec_pic_buffering_minus1);
    U(p->log2_min_luma_coding_block_size_minus3); U(p->log2_diff_max_min_luma_coding_block_size);
    U(p->log2_min_transform_block_size_minus2); U(p->log2_diff_max_min_transform_block_size);
    U(p->max_transform_hierarchy_depth_inter); U(p->max_transform_hierarchy_depth_intra);
    B(f.scaling_list_enabled_flag);
    if (f.scaling_list_enabled_flag) { B(1); hscaling(w,iq); }
    B(f.amp_enabled_flag); B(g.sample_adaptive_offset_enabled_flag); B(f.pcm_enabled_flag);
    if (f.pcm_enabled_flag) {
        hbits(w,4,p->pcm_sample_bit_depth_luma_minus1); hbits(w,4,p->pcm_sample_bit_depth_chroma_minus1);
        U(p->log2_min_pcm_luma_coding_block_size_minus3); U(p->log2_diff_max_min_pcm_luma_coding_block_size);
        B(f.pcm_loop_filter_disabled_flag);
    }
    U(0); /* short-term RPS carried by the slices */
    B(g.long_term_ref_pics_present_flag); if (g.long_term_ref_pics_present_flag) U(0);
    B(g.sps_temporal_mvp_enabled_flag); B(f.strong_intra_smoothing_enabled_flag); B(0); B(0);
    if (!hnal(w,33,out,cap,&used)) return 0;
    /* PPS: explicitly signal inferred deblock defaults and tile widths. */
    U(pid); U(0); B(g.dependent_slice_segments_enabled_flag); B(g.output_flag_present_flag);
    hbits(w,3,p->num_extra_slice_header_bits); B(f.sign_data_hiding_enabled_flag); B(g.cabac_init_present_flag);
    U(p->num_ref_idx_l0_default_active_minus1); U(p->num_ref_idx_l1_default_active_minus1);
    S(p->init_qp_minus26); B(f.constrained_intra_pred_flag); B(f.transform_skip_enabled_flag);
    B(f.cu_qp_delta_enabled_flag); if (f.cu_qp_delta_enabled_flag) U(p->diff_cu_qp_delta_depth);
    S(p->pps_cb_qp_offset); S(p->pps_cr_qp_offset); B(g.pps_slice_chroma_qp_offsets_present_flag);
    B(f.weighted_pred_flag); B(f.weighted_bipred_flag); B(f.transquant_bypass_enabled_flag);
    B(f.tiles_enabled_flag); B(f.entropy_coding_sync_enabled_flag);
    if (f.tiles_enabled_flag) {
        U(p->num_tile_columns_minus1); U(p->num_tile_rows_minus1); B(0);
        for (unsigned i=0; i<p->num_tile_columns_minus1; ++i) U(p->column_width_minus1[i]);
        for (unsigned i=0; i<p->num_tile_rows_minus1; ++i) U(p->row_height_minus1[i]);
        B(f.loop_filter_across_tiles_enabled_flag);
    }
    B(f.pps_loop_filter_across_slices_enabled_flag); B(1);
    B(g.deblocking_filter_override_enabled_flag); B(g.pps_disable_deblocking_filter_flag);
    if (!g.pps_disable_deblocking_filter_flag) { S(p->pps_beta_offset_div2); S(p->pps_tc_offset_div2); }
    B(0); B(g.lists_modification_present_flag); U(p->log2_parallel_merge_level_minus2);
    B(g.slice_segment_header_extension_present_flag); B(0);
#undef B
#undef U
#undef S
    return hnal(w,34,out,cap,&used) ? used : 0;
}
