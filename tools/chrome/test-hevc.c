/* Host-side checks; compile against the same libva headers as build.sh. */
#include "hevc.h"
#include <assert.h>
#include <stdio.h>
int main(void) {
    VAPictureParameterBufferHEVC p = {
        .pic_width_in_luma_samples=1920, .pic_height_in_luma_samples=1080,
        .log2_diff_max_min_luma_coding_block_size=3, .log2_diff_max_min_transform_block_size=3,
        .sps_max_dec_pic_buffering_minus1=5, .log2_max_pic_order_cnt_lsb_minus4=4
    };
    p.pic_fields.bits.chroma_format_idc=1;
    uint8_t out[8192], other[8192];
    for (unsigned rap=0;rap<2;rap++) for (unsigned id=0;id<=64;id++) {
        HBits w={0}; hbits(&w,8,rap?40:2); hbits(&w,8,1); hbits(&w,1,1);
        if (rap) hbits(&w,1,0);
        hue(&w,id);
        assert(hpps_id(w.rbsp,4)==(id==64 ? -1 : (int)id));
        assert(hpps_id(w.rbsp,3)<0);
        w.rbsp[2]&=127;
        assert(hpps_id(w.rbsp,4)<0);
    }
    size_t n=chrome_ps(&p,NULL,0,out,sizeof(out));
    assert(n>60 && n<sizeof(out));
    unsigned nal=32;
    for (size_t i=0;i+5<n;++i) {
        if (!memcmp(out+i,"\0\0\0\1",4)) {
            assert((out[i+4]>>1)==nal && out[i+5]==1);
            nal++; i+=5;
        } else if (!out[i] && !out[i+1]) assert(out[i+2]>=3);
    }
    assert(nal==35);
    for (size_t i=0;i<n;i++) {
        memset(other,0xcd,sizeof(other));
        assert(!chrome_ps(&p,NULL,0,other,i) && other[i]==0xcd);
    }
    assert(chrome_ps(&p,NULL,0,other,n)==n && !memcmp(out,other,n));
    p.bit_depth_luma_minus8=p.bit_depth_chroma_minus8=2;
    assert(chrome_ps(&p,NULL,3,other,sizeof(other))>0 && memcmp(out,other,n));
    p.pic_fields.bits.scaling_list_enabled_flag=1;
    assert(!chrome_ps(&p,NULL,3,out,sizeof(out)));
    VAIQMatrixBufferHEVC iq; memset(&iq,16,sizeof(iq));
    assert(chrome_ps(&p,&iq,3,out,sizeof(out))>n);
    p.num_short_term_ref_pic_sets=1; assert(!chrome_ps(&p,&iq,3,out,sizeof(out)));
    p.num_short_term_ref_pic_sets=0; p.num_long_term_ref_pic_sps=1;
    assert(!chrome_ps(&p,&iq,3,out,sizeof(out)));
    p.num_long_term_ref_pic_sps=0; p.num_tile_columns_minus1=20;
    assert(!chrome_ps(&p,&iq,3,out,sizeof(out)));
    HBits w={.pos=sizeof(w.rbsp)*8}; hbits(&w,1,1); assert(w.failed);
    puts("PASS: Chrome HEVC parameter sets, PPS IDs, bounds and rejection paths");
}
