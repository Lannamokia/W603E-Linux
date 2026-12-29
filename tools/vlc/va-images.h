/* Included by the VLC-only VA backend. All helpers without rk_ expect the
 * display mutex held. No MPP or surface pointer survives an unlocked wait. */
static uint64_t mono_ns(void) {
    struct timespec t;
    clock_gettime(CLOCK_MONOTONIC, &t);
    return (uint64_t)t.tv_sec * 1000000000 + t.tv_nsec;
}

static VAStatus wait_surface(RKDriver *d, VASurfaceID id, uint64_t timeout) {
    RKSurface *s = surface_by_id(d, id);
    if (!s) return VA_STATUS_ERROR_INVALID_SURFACE;
    uint64_t serial = s->serial, start = mono_ns();
    for (;;) {
        if (!s || s->serial != serial) return VA_STATUS_ERROR_INVALID_SURFACE;
        if (s->failed) return VA_STATUS_ERROR_DECODING_ERROR;
        if (s->decoded || !s->ctx_id) return VA_STATUS_SUCCESS;
        RKContext *c = context_by_id(d, s->ctx_id);
        if (!c) return VA_STATUS_ERROR_INVALID_CONTEXT;
        MppFrame frame = NULL;
        if (c->mpi->decode_get_frame(c->mpp, &frame) == MPP_OK && frame) {
            assign_mpp_frame(frame, c, d);
            continue;
        }
        if (mono_ns() - start >= timeout) {
            LOG("SyncSurface: TIMEOUT surface=0x%x", id);
            return VA_STATUS_ERROR_TIMEDOUT;
        }
        pthread_mutex_unlock(&d->mutex);
        usleep(1000);
        pthread_mutex_lock(&d->mutex);
        s = surface_by_id(d, id);
    }
}

static VAStatus rk_SyncSurface2(VADriverContextP ctx, VASurfaceID id, uint64_t ns) {
    LOCK_DRIVER(ctx);
    return wait_surface(d, id, ns);
}

static VAStatus rk_SyncSurface(VADriverContextP ctx, VASurfaceID id) {
    return rk_SyncSurface2(ctx, id, 3000000000ULL);
}

static VAStatus rk_QuerySurfaceStatus(VADriverContextP ctx, VASurfaceID id, VASurfaceStatus *status) {
    LOCK_DRIVER(ctx);
    VAStatus ret = wait_surface(d, id, 0);
    *status = ret == VA_STATUS_ERROR_TIMEDOUT ? VASurfaceRendering : VASurfaceReady;
    return ret == VA_STATUS_ERROR_TIMEDOUT ? VA_STATUS_SUCCESS : ret;
}

static VAStatus get_surface(RKDriver *d, VASurfaceID id, RKSurface **out) {
    VAStatus ret = wait_surface(d, id, 3000000000ULL);
    if (ret) return ret;
    *out = surface_by_id(d, id);
    return ensure_dma(*out) ? VA_STATUS_SUCCESS : VA_STATUS_ERROR_ALLOCATION_FAILED;
}

static VAImageFormat image_format(bool ten) {
    return (VAImageFormat){ .fourcc = ten ? VA_FOURCC_P010 : VA_FOURCC_NV12,
        .byte_order = VA_LSB_FIRST, .bits_per_pixel = ten ? 24 : 12 };
}

static VAStatus rk_ExportSurfaceHandle(VADriverContextP ctx, VASurfaceID id,
                                      uint32_t type, uint32_t flags, void *desc) {
    if (type != VA_SURFACE_ATTRIB_MEM_TYPE_DRM_PRIME_2) return VA_STATUS_ERROR_UNSUPPORTED_MEMORY_TYPE;
    if (!desc) return VA_STATUS_ERROR_INVALID_PARAMETER;
    LOCK_DRIVER(ctx);
    RKSurface *s;
    VAStatus ret = get_surface(d, id, &s);
    if (ret) return ret;
    int fd = fcntl(s->prime_fd, F_DUPFD_CLOEXEC, 0);
    if (fd < 0) return VA_STATUS_ERROR_ALLOCATION_FAILED;
    VADRMPRIMESurfaceDescriptor *p = desc;
    bool composed = flags & VA_EXPORT_SURFACE_COMPOSED_LAYERS;
    *p = (VADRMPRIMESurfaceDescriptor){ .fourcc = image_format(s->ten).fourcc,
        .width = s->width, .height = s->height, .num_objects = 1,
        .objects = {{ .fd = fd, .size = s->pvsize, .drm_format_modifier = 0 }},
        .num_layers = composed ? 1 : 2 };
    for (int i = 0; i < 2; ++i) {
        int layer = composed ? 0 : i, plane = composed ? i : 0;
        p->layers[layer].num_planes = composed ? 2 : 1;
        p->layers[layer].drm_format = composed ? p->fourcc : i ?
            (s->ten ? VA_FOURCC('G','R','3','2') : VA_FOURCC('G','R','8','8')) :
            (s->ten ? VA_FOURCC('R','1','6',' ') : VA_FOURCC('R','8',' ',' '));
        p->layers[layer].pitch[plane] = s->pitch;
        p->layers[layer].offset[plane] = i * s->rows * s->pitch;
    }
    LOG("ExportSurfaceHandle: surface=0x%x decoded=%d ten=%d", id, s->decoded, s->ten);
    return VA_STATUS_SUCCESS;
}

static VAStatus rk_QueryImageFormats(VADriverContextP ctx, VAImageFormat *list, int *n) {
    (void)ctx;
    list[0] = image_format(false);
    list[1] = image_format(true);
    *n = 2;
    return VA_STATUS_SUCCESS;
}

/* Derived images own an independent mapping, not the surface's mmap.
 * Destroying an image must never free or invalidate the decoder's view. */
static VAStatus make_image(RKDriver *d, VAImage *img, int w, int h, bool ten, RKSurface *s) {
    unsigned i = 0;
    while (i < MAX_BUFFERS && d->buffers[i].used) ++i;
    if (i == MAX_BUFFERS) return VA_STATUS_ERROR_ALLOCATION_FAILED;
    int pitch = s ? s->pitch : ((w + 15) & ~15) * (ten ? 2 : 1);
    int offset = pitch * (s ? s->rows : h);
    int size = offset * 3 / 2;
    int fd = -1;
    void *data;
    if (s) {
        fd = fcntl(s->prime_fd, F_DUPFD_CLOEXEC, 0);
        if (fd < 0) return VA_STATUS_ERROR_ALLOCATION_FAILED;
        data = mmap(NULL, size, PROT_READ | PROT_WRITE, MAP_SHARED, fd, 0);
        if (data == MAP_FAILED) { close(fd); return VA_STATUS_ERROR_ALLOCATION_FAILED; }
    } else {
        data = calloc(1, size);
        if (!data) return VA_STATUS_ERROR_ALLOCATION_FAILED;
    }
    *img = (VAImage){ .image_id = BUFFER_ID_BASE + i, .buf = BUFFER_ID_BASE + i,
        .format = image_format(ten), .width = w, .height = h, .data_size = size,
        .num_planes = 2, .pitches = {pitch, pitch}, .offsets = {0, offset} };
    d->buffers[i] = (RKBuffer){ .used = true, .type = VAImageBufferType, .num_elements = 1,
        .data = data, .size = size, .derived = !!s, .dma_fd = fd, .image = *img };
    return VA_STATUS_SUCCESS;
}

static VAStatus rk_CreateImage(VADriverContextP ctx, VAImageFormat *fmt, int w, int h, VAImage *img) {
    LOCK_DRIVER(ctx);
    if (!valid_dimensions(w, h) || !fmt || !img) return VA_STATUS_ERROR_INVALID_PARAMETER;
    if (fmt->fourcc != VA_FOURCC_NV12 && fmt->fourcc != VA_FOURCC_P010) return VA_STATUS_ERROR_INVALID_IMAGE_FORMAT;
    return make_image(d, img, w, h, fmt->fourcc == VA_FOURCC_P010, NULL);
}

static VAStatus rk_DeriveImage(VADriverContextP ctx, VASurfaceID id, VAImage *img) {
    LOCK_DRIVER(ctx);
    RKSurface *s;
    VAStatus ret = get_surface(d, id, &s);
    if (ret) return ret;
    LOG("DeriveImage: surface=0x%x ten=%d", id, s->ten);
    return make_image(d, img, s->width, s->height, s->ten, s);
}

static VAStatus rk_DestroyImage(VADriverContextP ctx, VAImageID id) {
    LOCK_DRIVER(ctx);
    RKBuffer *b = buffer_by_id(d, id);
    if (!b || b->type != VAImageBufferType) return VA_STATUS_ERROR_INVALID_IMAGE;
    release_buffer(b);
    return VA_STATUS_SUCCESS;
}

static VAStatus rk_SetImagePalette(VADriverContextP ctx, VAImageID id, unsigned char *palette) {
    (void)ctx; (void)id; (void)palette;
    return VA_STATUS_ERROR_UNIMPLEMENTED;
}

static VAStatus rk_GetImage(VADriverContextP ctx, VASurfaceID id, int x, int y,
                            unsigned w, unsigned h, VAImageID image) {
    LOCK_DRIVER(ctx);
    RKSurface *s;
    VAStatus ret = get_surface(d, id, &s);
    if (ret) return ret;
    RKBuffer *b = buffer_by_id(d, image);
    if (!b || b->type != VAImageBufferType || b->derived || b->image.image_id != image)
        return VA_STATUS_ERROR_INVALID_IMAGE;
    if (x || y || w != b->image.width || h != b->image.height ||
        w > (unsigned)s->width || h > (unsigned)s->height ||
        b->image.format.fourcc != image_format(s->ten).fourcc) return VA_STATUS_ERROR_INVALID_PARAMETER;
    if (!dma_sync(s->prime_fd, DMA_BUF_SYNC_START | DMA_BUF_SYNC_READ)) return VA_STATUS_ERROR_OPERATION_FAILED;
    for (unsigned plane = 0; plane < 2; ++plane) {
        uint8_t *dst = (uint8_t *)b->data + b->image.offsets[plane];
        uint8_t *src = (uint8_t *)s->pvptr + plane * s->pitch * s->rows;
        for (unsigned r = 0; r < (h >> plane); ++r)
            memcpy(dst + r * b->image.pitches[plane], src + r * s->pitch, w * (s->ten ? 2 : 1));
    }
    return dma_sync(s->prime_fd, DMA_BUF_SYNC_END | DMA_BUF_SYNC_READ) ? VA_STATUS_SUCCESS : VA_STATUS_ERROR_OPERATION_FAILED;
}

static VAStatus rk_AcquireBufferHandle(VADriverContextP ctx, VABufferID id, VABufferInfo *info) {
    LOCK_DRIVER(ctx);
    RKBuffer *b = buffer_by_id(d, id);
    if (!b || !b->derived || b->mapped) return VA_STATUS_ERROR_INVALID_BUFFER;
    if (info->mem_type && !(info->mem_type & VA_SURFACE_ATTRIB_MEM_TYPE_DRM_PRIME))
        return VA_STATUS_ERROR_UNSUPPORTED_MEMORY_TYPE;
    if (!b->refs) {
        b->handle = fcntl(b->dma_fd, F_DUPFD_CLOEXEC, 0);
        if (b->handle < 0) return VA_STATUS_ERROR_ALLOCATION_FAILED;
    }
    b->refs++;
    *info = (VABufferInfo){ .type = VAImageBufferType, .handle = b->handle,
        .mem_type = VA_SURFACE_ATTRIB_MEM_TYPE_DRM_PRIME, .mem_size = b->size };
    return VA_STATUS_SUCCESS;
}

static VAStatus rk_ReleaseBufferHandle(VADriverContextP ctx, VABufferID id) {
    LOCK_DRIVER(ctx);
    RKBuffer *b = buffer_by_id(d, id);
    if (!b || !b->derived || !b->refs) return VA_STATUS_ERROR_INVALID_BUFFER;
    if (!--b->refs) close(b->handle);
    return VA_STATUS_SUCCESS;
}
