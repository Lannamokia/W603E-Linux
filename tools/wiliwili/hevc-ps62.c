/* W603E #16: bridge MP4 HEVC extradata to the existing Rockchip VA driver.
 * This is ONLY for wiliwili's Flatpak with FFmpeg 8.x. The desktop's
 * /usr/local/lib/w603e-hevc-ps.so targets libavcodec.so.61, not .62.
 * Do not interpose send_packet or touch packet data. Let FFmpeg validate
 * and convert the HEVC configuration record via its public BSF API. */
#define _GNU_SOURCE
#include <dlfcn.h>
#include <errno.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>
#include <libavcodec/avcodec.h>
#include <libavcodec/bsf.h>
#if LIBAVCODEC_VERSION_MAJOR != 62
#error Build this shim with FFmpeg 8 headers
#endif

static void publish_ps(const AVCodecContext *ctx)
{
    char dest[80], tmp[96];
    snprintf(dest, sizeof(dest), "/dev/shm/w603e-hevc-ps-%ld", (long)getpid());
    /* A subsequent video must not receive the previous stream's VPS/SPS/PPS. */
    unlink(dest);
    if (!ctx->extradata || ctx->extradata_size <= 0) return;

    /* No DT_NEEDED on libavcodec: helper binaries in the sandbox can still
     * start without loading FFmpeg. Resolve only the ABI this code targets. */
#define RESOLVE(sym) __typeof__(&sym) fn_##sym = dlvsym(RTLD_NEXT, #sym, "LIBAVCODEC_62"); if (!fn_##sym) return
    RESOLVE(av_bsf_get_by_name);
    RESOLVE(av_bsf_alloc);
    RESOLVE(av_bsf_init);
    RESOLVE(av_bsf_free);
    RESOLVE(avcodec_parameters_from_context);
#undef RESOLVE
    AVBSFContext *bsf = NULL;
    const AVBitStreamFilter *filter = fn_av_bsf_get_by_name("hevc_mp4toannexb");
    if (!filter || fn_av_bsf_alloc(filter, &bsf) < 0) return;
    bsf->time_base_in = (AVRational){1, 90000};
    if (fn_avcodec_parameters_from_context(bsf->par_in, ctx) < 0 || fn_av_bsf_init(bsf) < 0) goto done;
    const uint8_t *ps = bsf->par_out->extradata;
    int len = bsf->par_out->extradata_size;
    if (!ps || len < 5 || len > 65536 || ps[0] || ps[1] ||
        (ps[2] != 1 && (ps[2] || ps[3] != 1))) goto done;
    snprintf(tmp, sizeof(tmp), "%s.XXXXXX", dest);
    int fd = mkstemp(tmp);
    if (fd < 0) goto done;
    ssize_t written = write(fd, ps, len);
    if (close(fd) || written != len || rename(tmp, dest)) unlink(tmp);
done:
    fn_av_bsf_free(&bsf);
}

int avcodec_open2(AVCodecContext *ctx, const AVCodec *codec, AVDictionary **opts)
{
    __typeof__(&avcodec_open2) real_open = dlvsym(RTLD_NEXT, "avcodec_open2", "LIBAVCODEC_62");
    if (!real_open) return AVERROR(ENOSYS);
    int ret = real_open(ctx, codec, opts);
    const char *app = getenv("FLATPAK_ID");
    if (ret == 0 && app && !strcmp(app, "cn.xfangfang.wiliwili") && ctx->codec_id == AV_CODEC_ID_HEVC)
        publish_ps(ctx);
    return ret;
}
