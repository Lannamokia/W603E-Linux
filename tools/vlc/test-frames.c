/* Test FFmpeg local loading, hvcC and Annex B, including repeated B frames.
 * Input: LE32 length + extradata, then LE32 length + packet records (MP4). */
#define _GNU_SOURCE
#include <dlfcn.h>
#include <assert.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <libavcodec/avcodec.h>
#include <libavutil/hwcontext.h>
#include <libavutil/hwcontext_vaapi.h>
#define SYM(lib,fn) __typeof__(&fn) f_##fn=dlsym(lib,#fn); assert(f_##fn)
static enum AVPixelFormat hw(AVCodecContext *ctx,const enum AVPixelFormat *fmt) {
    (void)ctx;
    for (;*fmt!=AV_PIX_FMT_NONE;fmt++) if (*fmt==AV_PIX_FMT_VAAPI) return *fmt;
    return AV_PIX_FMT_NONE;
}
static unsigned read_one(FILE *f, uint8_t *p) {
    unsigned n;
    if (!fread(&n,4,1,f)) return 0;
    assert(n && n<=2000000 && fread(p,n,1,f)==1); memset(p+n,0,AV_INPUT_BUFFER_PADDING_SIZE); return n;
}
static uint8_t data[2000000+AV_INPUT_BUFFER_PADDING_SIZE];
static unsigned count=0;
int main(int argc,char **argv) {
    assert(argc>=3);
    int hevc=strcmp(argv[2],"avc")!=0, gpu=argc>3;
    FILE *input=fopen(argv[1],"rb"); assert(input);
    void *lib=dlopen("libavcodec.so.61",RTLD_NOW|RTLD_LOCAL);
    if(!lib){puts(dlerror());return 2;}
    SYM(lib,avcodec_find_decoder); SYM(lib,avcodec_alloc_context3); SYM(lib,av_frame_alloc);
    SYM(lib,av_frame_free); SYM(lib,av_mallocz); SYM(lib,avcodec_receive_frame); SYM(lib,av_frame_unref);
    SYM(lib,av_hwdevice_ctx_create); SYM(lib,av_hwframe_transfer_data);
    SYM(RTLD_DEFAULT,avcodec_open2); SYM(RTLD_DEFAULT,avcodec_send_packet); SYM(RTLD_DEFAULT,avcodec_free_context);
    size_t (*ps)(const uint8_t *,size_t,uint8_t **)=dlsym(RTLD_DEFAULT,"w603e_vlc_ps"); assert(ps);
    const AVCodec *codec=f_avcodec_find_decoder(hevc?AV_CODEC_ID_HEVC:AV_CODEC_ID_H264); assert(codec);
    AVCodecContext *c=f_avcodec_alloc_context3(codec); assert(c);
    c->thread_count=1; c->extra_hw_frames=0;
    int n=read_one(input,data); c->extradata_size=n;
    c->extradata=f_av_mallocz(n+AV_INPUT_BUFFER_PADDING_SIZE); memcpy(c->extradata,data,n);
    if (gpu) {
        assert(!f_av_hwdevice_ctx_create(&c->hw_device_ctx, AV_HWDEVICE_TYPE_VAAPI, argv[3],NULL,0));
        c->get_format=hw;
    }
    assert(!f_avcodec_open2(c,codec,NULL));
    AVFrame *frame=f_av_frame_alloc(), *cpu=f_av_frame_alloc(); size_t first=0;
    for (;;) {
        n=read_one(input,data);
        AVPacket pkt={.data=data,.size=n,.pts=AV_NOPTS_VALUE,.dts=AV_NOPTS_VALUE};
        assert(!f_avcodec_send_packet(c,n?&pkt:NULL));
        if (hevc) {
            uint8_t *copy=NULL;
            size_t len=ps(data+4,n>4?n-4:0,&copy);
            if (!first) first=len;
            assert(len==first && len>30 && len<200); free(copy);
        }
        int rc;
        while (!(rc=f_avcodec_receive_frame(c,frame))) {
            if (gpu) {
                assert(frame->format==AV_PIX_FMT_VAAPI);
                assert(f_av_hwframe_transfer_data(cpu,frame,0)==0);
                assert(cpu->format==(!strcmp(argv[2],"main10")?AV_PIX_FMT_P010LE:AV_PIX_FMT_NV12));
            }
            AVFrame *f=gpu?cpu:frame;
            if (count==0 || count==35 || count==71) {
                printf("frame=%u %dx%d format=%d luma",count,f->width,f->height,f->format);
                for(int i=0;i<8;i++) {
                    uint8_t *row=f->data[0]+(f->height/2)*f->linesize[0];
                    int x=(i*2+1)*f->width/16;
                    printf(" %d",!strcmp(argv[2],"main10")?((uint16_t*)row)[x]>>(gpu?6:0):row[x]);
                }
                puts("");
            }
            count++; f_av_frame_unref(cpu); f_av_frame_unref(frame);
        }
        assert(rc==AVERROR(EAGAIN) || rc==AVERROR_EOF);
        if (!n) break;
    }
    f_av_frame_free(&cpu); f_av_frame_free(&frame); f_avcodec_free_context(&c);
    uint8_t *stale=NULL; assert(!ps(NULL,0,&stale));
    printf("frames=%u ps_bytes=%zu hw=%d\n",count,first,gpu);
    return count==72 ? 0 : 1;
}
