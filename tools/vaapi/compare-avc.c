/* Compare two decoders using the same video packets. No sound, no exported frames. */
#include <libavformat/avformat.h>
#include <libavcodec/avcodec.h>
#include <libavutil/hwcontext.h>
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <assert.h>
static enum AVPixelFormat choose(AVCodecContext *c, const enum AVPixelFormat *fmt) {
    (void)c;
    for (; *fmt != AV_PIX_FMT_NONE; ++fmt) if (*fmt == AV_PIX_FMT_VAAPI) return *fmt;
    return AV_PIX_FMT_NONE;
}
#define OK(call) do {int e=(call); if (e<0) {fprintf(stderr,"line %d: %s\n",__LINE__,av_err2str(e));return 2;}} while(0)
int main(int argc, char **argv) {
    if(argc!=4 || atoi(argv[3])<=0) return 1;
    AVFormatContext *ic=NULL;
    av_log_set_level(AV_LOG_ERROR);
    OK(avformat_open_input(&ic,argv[1],NULL,NULL));
    OK(avformat_find_stream_info(ic,NULL));
    int vi=av_find_best_stream(ic,AVMEDIA_TYPE_VIDEO,-1,-1,NULL,0);
    assert(vi>=0);
    AVStream *v=ic->streams[vi];
    assert(v->codecpar->codec_id==AV_CODEC_ID_H264);
    const AVCodec *codec=avcodec_find_decoder(AV_CODEC_ID_H264);
    AVCodecContext *soft=avcodec_alloc_context3(codec), *hard=avcodec_alloc_context3(codec);
    OK(avcodec_parameters_to_context(soft,v->codecpar));
    OK(avcodec_parameters_to_context(hard,v->codecpar));
    soft->thread_count=hard->thread_count=1;
    hard->get_format=choose;
    OK(av_hwdevice_ctx_create(&hard->hw_device_ctx,AV_HWDEVICE_TYPE_VAAPI,"/dev/dri/renderD128",NULL,0));
    OK(avcodec_open2(soft,codec,NULL)); OK(avcodec_open2(hard,codec,NULL));
    int at=atoi(argv[2]), frames=atoi(argv[3]);
    if(at) OK(av_seek_frame(ic,vi,(v->start_time==AV_NOPTS_VALUE ? 0 : v->start_time)+av_rescale_q(at,(AVRational){1,1},v->time_base),AVSEEK_FLAG_BACKWARD));
    AVPacket *pkt=av_packet_alloc();
    AVFrame *a=av_frame_alloc(), *b=av_frame_alloc(), *nv=av_frame_alloc();
    int got=0, same=0, started=0;
    uint64_t sum[3]={0}, total[3]={0}; int64_t first=AV_NOPTS_VALUE;
    while (got<frames && av_read_frame(ic,pkt)>=0) {
        if(pkt->stream_index!=vi || (!started && !(pkt->flags&AV_PKT_FLAG_KEY))) {av_packet_unref(pkt); continue;}
        started=1;
        OK(avcodec_send_packet(soft,pkt)); OK(avcodec_send_packet(hard,pkt)); av_packet_unref(pkt);
        int rc=avcodec_receive_frame(soft,a), rh=avcodec_receive_frame(hard,b);
        if(rc==AVERROR(EAGAIN) && rh==rc) continue;
        OK(rc); OK(rh);
        assert(a->pts==b->pts && a->format==AV_PIX_FMT_YUV420P && b->format==AV_PIX_FMT_VAAPI);
        if(!got) first=a->pts;
        OK(av_hwframe_transfer_data(nv,b,0));
        assert(nv->format==AV_PIX_FMT_NV12 && nv->width>=a->width && nv->height>=a->height);
        uint64_t loss=0;
        for(int p=0;p<3;p++) {
            int h=a->height>>(p!=0), w=a->width>>(p!=0);
            uint64_t plane=0;
            for(int y=0;y<h;y++) {
                const uint8_t *l=a->data[p]+y*a->linesize[p];
                const uint8_t *r=nv->data[p!=0]+y*nv->linesize[p!=0]+(p==2);
                for(int x=0;x<w;x++) { int diff=l[x]-r[x<<(p!=0)]; plane+=diff*diff; }
            }
            loss+=plane; sum[p]+=plane; total[p]+=(uint64_t)w*h;
        }
        got++; same+=!loss;
        av_frame_unref(a);av_frame_unref(b);av_frame_unref(nv);
    }
    printf("H264 %dx%d at=%ds first_pts=%lld frames=%d identical=%d YUV_PSNR",soft->width,soft->height,at,(long long)first,got,same);
    for(int p=0;p<3;p++) printf(" %.2f",sum[p]?10*log10(65025.0*total[p]/sum[p]):INFINITY);
    puts("");
    av_frame_free(&a);av_frame_free(&b);av_frame_free(&nv);av_packet_free(&pkt);
    avcodec_free_context(&soft);avcodec_free_context(&hard);avformat_close_input(&ic);
    return got != frames ? 3 : same != got ? 4 : 0;
}
