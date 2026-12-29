/* VLC 3 loads libavcodec locally. Provide MPP with HEVC parameter sets that
 * VA's slice-only interface does not carry. No shared files or packet edits.
 * Both hvcC and Annex B are parsed by boundaries, never scanning raw slice
 * payload for NAL types. Match a slice prefix when decoders overlap. */
#define _GNU_SOURCE
#include <dlfcn.h>
#include <pthread.h>
#include <errno.h>
#include <stdlib.h>
#include <string.h>
#include <libavcodec/avcodec.h>
#if LIBAVCODEC_VERSION_MAJOR != 61
#error Use the FFmpeg 7 ABI headers
#endif

enum { MAX_STREAMS = 4, MAX_PS = 65536, PREFIX = 24, HISTORY = 64 };
struct sets {
    unsigned mask, used;
    unsigned char data[MAX_PS];
};
struct stream {
    AVCodecContext *ctx;
    int length_size;
    struct sets ps;
    unsigned char prefix[HISTORY][PREFIX];
    unsigned next;
};
static struct stream streams[MAX_STREAMS];
static pthread_mutex_t lock = PTHREAD_MUTEX_INITIALIZER;

static unsigned be(const uint8_t *p, int n) {
    unsigned v = 0;
    while (n--) v = (v << 8) | *p++;
    return v;
}

static int add_nal(struct sets *sets, struct stream *s, const uint8_t *p, size_t n) {
    if (n < 2 || (p[0] & 0x80) || !(p[1] & 7)) return -1;
    unsigned type = (p[0] >> 1) & 63;
    if (type <= 31 && n >= PREFIX && s)
        memcpy(s->prefix[s->next++ % HISTORY], p, PREFIX);
    if (type < 32 || type > 34) return 0;
    if (n < 3 || n > MAX_PS - 4 || sets->used > MAX_PS - 4 - n) return -1;
    memcpy(sets->data + sets->used, "\0\0\0\1", 4);
    memcpy(sets->data + sets->used + 4, p, n);
    sets->used += 4 + n;
    sets->mask |= 1u << (type - 32);
    return 0;
}

static int hvcc(struct sets *sets, const uint8_t *p, size_t n) {
    if (n < 23 || p[0] != 1) return -1;
    unsigned arrays = p[22];
    size_t off = 23;
    for (unsigned i = 0; i < arrays; ++i) {
        if (n - off < 3) return -1;
        unsigned count = be(p + off + 1, 2);
        off += 3;
        for (unsigned j = 0; j < count; ++j) {
            if (n - off < 2) return -1;
            unsigned len = be(p + off, 2);
            off += 2;
            if (len > n - off || add_nal(sets, NULL, p + off, len)) return -1;
            off += len;
        }
    }
    return 0;
}

static size_t start_code(const uint8_t *p, size_t n, size_t i) {
    for (; i + 3 <= n; ++i)
        if (!p[i] && !p[i+1] && p[i+2] == 1) return i;
    return n;
}

static int packet(struct sets *sets, struct stream *s, const uint8_t *p, size_t n) {
    if (s->length_size) {
        unsigned len = s->length_size;
        while (n) {
            if (n < len) return -1;
            unsigned bytes = be(p, len);
            n -= len; p += len;
            if (bytes > n || add_nal(sets, s, p, bytes)) return -1;
            n -= bytes; p += bytes;
        }
    } else {
        size_t off = start_code(p, n, 0);
        while (off < n) {
            size_t begin = off + 3;
            off = start_code(p, n, begin);
            size_t end = off;
            while (end > begin && !p[end-1]) --end;
            if (add_nal(sets, s, p + begin, end - begin)) return -1;
        }
    }
    return 0;
}

static void capture(struct stream *s, const uint8_t *p, int n, int config) {
    if (!p || n < 3) return;
    struct sets sets;
    sets.used = sets.mask = 0;
    if (config && p[0] == 1) {
        if (hvcc(&sets, p, n)) return;
        s->length_size = 1 + (p[21] & 3);
    } else if (packet(&sets, s, p, n)) return;
    if (sets.mask == 7) {
        memcpy(s->ps.data, sets.data, sets.used);
        s->ps.used = sets.used;
    }
}

/* The caller owns the snapshot. Never hand out pointers to a live codec. */
size_t w603e_vlc_ps(const uint8_t *slice, size_t n, uint8_t **out) {
    pthread_mutex_lock(&lock);
    struct stream *match = NULL, *last = NULL;
    unsigned count = 0;
    for (int i = 0; i < MAX_STREAMS; ++i) {
        struct stream *s = &streams[i];
        if (!s->ctx || !s->ps.used) continue;
        ++count; last = s;
        if (n >= PREFIX) for (unsigned j = 0; j < HISTORY && j < s->next; ++j)
            if (!memcmp(slice, s->prefix[j], PREFIX)) { match = s; break; }
    }
    if (!match && count == 1) match = last;
    size_t len = match ? match->ps.used : 0;
    *out = len ? malloc(len) : NULL;
    if (*out) memcpy(*out, match->ps.data, len);
    pthread_mutex_unlock(&lock);
    return *out ? len : 0;
}

static void *resolve(const char *name) {
    void *p = dlvsym(RTLD_NEXT, name, "LIBAVCODEC_61");
    if (!p) {
        void *lib = dlopen("libavcodec.so.61", RTLD_LAZY | RTLD_NOLOAD);
        if (lib) { p = dlvsym(lib, name, "LIBAVCODEC_61"); dlclose(lib); }
    }
    return p;
}

int avcodec_open2(AVCodecContext *ctx, const AVCodec *codec, AVDictionary **opts) {
    __typeof__(&avcodec_open2) fn = resolve("avcodec_open2");
    if (!fn) return AVERROR(ENOSYS);
    int ret = fn(ctx, codec, opts);
    if (ret || ctx->codec_id != AV_CODEC_ID_HEVC) return ret;
    pthread_mutex_lock(&lock);
    struct stream *slot = NULL;
    for (int i = 0; i < MAX_STREAMS; ++i) {
        if (streams[i].ctx == ctx) { slot = &streams[i]; break; }
        if (!streams[i].ctx) slot = &streams[i];
    }
    if (slot) {
        memset(slot, 0, sizeof(*slot));
        slot->ctx = ctx;
        capture(slot, ctx->extradata, ctx->extradata_size, 1);
    }
    pthread_mutex_unlock(&lock);
    return ret;
}

int avcodec_send_packet(AVCodecContext *ctx, const AVPacket *pkt) {
    __typeof__(&avcodec_send_packet) fn = resolve("avcodec_send_packet");
    if (!fn) return AVERROR(ENOSYS);
    if (ctx && ctx->codec_id == AV_CODEC_ID_HEVC && pkt) {
        pthread_mutex_lock(&lock);
        for (int i = 0; i < MAX_STREAMS; ++i) if (streams[i].ctx == ctx) {
            capture(&streams[i], pkt->data, pkt->size, 0);
            break;
        }
        pthread_mutex_unlock(&lock);
    }
    return fn(ctx, pkt);
}

void avcodec_free_context(AVCodecContext **ctx) {
    __typeof__(&avcodec_free_context) fn = resolve("avcodec_free_context");
    if (!fn) return;
    AVCodecContext *old = ctx ? *ctx : NULL;
    fn(ctx);
    if (!old) return;
    pthread_mutex_lock(&lock);
    for (int i = 0; i < MAX_STREAMS; ++i) if (streams[i].ctx == old) streams[i].ctx = NULL;
    pthread_mutex_unlock(&lock);
}
