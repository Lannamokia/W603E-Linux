/* No display server needed. Run on W603E as a regular video-group user. */
#include <assert.h>
#include <dlfcn.h>
#include <fcntl.h>
#include <stdio.h>
#include <unistd.h>
#include <stdlib.h>
#include <pthread.h>
#include <va/va_backend.h>
#include <va/va_drmcommon.h>
#include "pixels.h"

static void test_pixels(void) {
    const int w = 1920, h = 1080, stride = 2496, rows = 1088, pitch = w*2;
    size_t inlen = (rows + h/2 - 1) * stride + w*10/8;
    size_t outlen = (rows + h/2) * pitch;
    uint8_t *src = calloc(1, inlen), *dst = calloc(1, outlen + 32);
    assert(src && dst);
    for (int y = 0; y < rows + h/2; ++y) for (int x = 0; x < w; ++x) {
        unsigned value = (x * 523 + y) % 1024;
        for (int k = 0; k < 10; k++) {
            int bit = x * 10 + k;
            src[stride*y + bit/8] |= ((value >> k) & 1) << (bit%8);
        }
    }
    assert(!copy420(dst, outlen-1,pitch,rows,src,inlen,stride,rows,w,h,true));
    assert(!copy420(dst,outlen,pitch,rows,src,inlen-1,stride,rows,w,h,true));
    assert(!copy420(dst,outlen,pitch,rows,src,inlen,w,rows,w,h,true));
    assert(copy420(dst,outlen,pitch,rows,src,inlen,stride,rows,w,h,true));
    for (int y = 0; y < rows + h/2; ++y) for (int x = 0; x < w; ++x)
        assert(((uint16_t*)dst)[w*y+x] == ((y >= h && y < rows) ? 0 : ((x*523 + y)%1024)<<6));
    for (int i=0; i<32; i++) assert(!dst[outlen+i]);
    free(src); free(dst);
    puts("PASS: packed 2496x1088 to P010 (Y/UV, padding, short source and short destination)");
}
static struct VADriverVTable v;
static struct VADriverContext ctx = { .vtable = &v };
#define OK(f,...) assert(v.va##f(&ctx, __VA_ARGS__) == VA_STATUS_SUCCESS)
static void *sync_thread(void *arg) {
    assert(v.vaSyncSurface(&ctx, *(VASurfaceID *)arg) == VA_STATUS_ERROR_DECODING_ERROR);
    return NULL;
}
int main(int argc, char **argv) {
    test_pixels();
    if (argc < 2) return 0;
    void *so = dlopen(argv[1], RTLD_NOW);
    if (!so) { puts(dlerror()); return 1; }
    VAStatus (*init)(VADriverContextP) = dlsym(so, "__vaDriverInit_1_20");
    assert(init && init(&ctx) == VA_STATUS_SUCCESS);
    for (int ten=0; ten<2; ++ten) {
        VASurfaceID ids[36];
        OK(CreateSurfaces2, ten ? VA_RT_FORMAT_YUV420_10 : VA_RT_FORMAT_YUV420, 1920,1080,ids,36,NULL,0);
        VAImage a,b;
        OK(DeriveImage,ids[0],&a);
        assert(a.format.fourcc == (ten ? VA_FOURCC_P010 : VA_FOURCC_NV12));
        assert(a.data_size == 1920*1088*3/(ten?1:2));
        VABufferInfo info = { .mem_type = VA_SURFACE_ATTRIB_MEM_TYPE_DRM_PRIME };
        OK(AcquireBufferHandle,a.buf,&info); OK(AcquireBufferHandle,a.buf,&info);
        assert(info.mem_size == a.data_size && info.type == VAImageBufferType);
        OK(ReleaseBufferHandle,a.buf); assert(fcntl(info.handle,F_GETFD)>=0);
        OK(ReleaseBufferHandle,a.buf); assert(fcntl(info.handle,F_GETFD)<0);
        void *ptr;
        OK(MapBuffer,a.buf,&ptr);
        ((uint8_t*)ptr)[a.offsets[1]+539*a.pitches[1]+a.pitches[1]-1] = 0x5a;
        OK(UnmapBuffer,a.buf);
        OK(CreateImage,&a.format,1920,1080,&b);
        OK(GetImage,ids[0],0,0,1920,1080,b.image_id);
        OK(MapBuffer,b.buf,&ptr); assert(((uint8_t*)ptr)[b.data_size-1]==0x5a); OK(UnmapBuffer,b.buf);
        OK(DestroyImage,b.image_id);
        VADRMPRIMESurfaceDescriptor desc;
        OK(ExportSurfaceHandle,ids[0],VA_SURFACE_ATTRIB_MEM_TYPE_DRM_PRIME_2,0,&desc);
        assert(desc.num_layers==2 && desc.layers[1].offset[0]==a.offsets[1]);
        assert(desc.layers[1].drm_format==(ten?VA_FOURCC('G','R','3','2'):VA_FOURCC('G','R','8','8')));
        close(desc.objects[0].fd);
        VAConfigID cfg; VAContextID cid;
        OK(CreateConfig,ten?VAProfileHEVCMain10:VAProfileHEVCMain,VAEntrypointVLD,NULL,0,&cfg);
        OK(CreateContext,cfg,1920,1080,VA_PROGRESSIVE,ids,36,&cid);
        OK(BeginPicture,cid,ids[1]);
        pthread_t t;
        assert(!pthread_create(&t,NULL,sync_thread,&ids[1])); usleep(30000);
        OK(DestroyContext,cid); pthread_join(t,NULL);
        assert(v.vaExportSurfaceHandle(&ctx,ids[1],VA_SURFACE_ATTRIB_MEM_TYPE_DRM_PRIME_2,0,&desc)!=VA_STATUS_SUCCESS);
        OK(DestroyConfig,cfg); OK(DestroySurfaces,ids,36); OK(DestroyImage,a.image_id);
        printf("PASS: %s VA image, handle, DMA-BUF, readback, concurrent context teardown\n",ten?"P010":"NV12");
    }
    assert(!v.vaTerminate(&ctx));
    dlclose(so);
}
