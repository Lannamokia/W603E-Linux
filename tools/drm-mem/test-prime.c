// W603E RK3568: own 128x128 PRIME buffers only; no displays or modesets.
#include <drm/panfrost_drm.h>
#include <errno.h>
#include <fcntl.h>
#include <gbm.h>
#include <dri3.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/ioctl.h>
#include <sys/stat.h>
#include <unistd.h>

#define N 6
#define DRI "/dev/dri/by-path/platform-"
static void fail(const char *msg) { perror(msg); exit(2); }
static int open_drm(const char *name, const char *driver)
{
    char buf[32] = {0};
    struct drm_version ver = {.name = buf, .name_len = sizeof(buf) - 1};
    int fd = open(name, O_RDWR | O_CLOEXEC);
    if (fd < 0 || ioctl(fd, DRM_IOCTL_VERSION, &ver)) fail(name);
    if (strcmp(buf, driver)) {
        fprintf(stderr, "Unexpected DRM driver %s on %s\n", buf, name);
        exit(2);
    }
    return fd;
}
static void release(int fd, unsigned int handle)
{
    struct drm_gem_close req = {.handle = handle};
    if (ioctl(fd, DRM_IOCTL_GEM_CLOSE, &req)) fail("GEM_CLOSE");
}
static int export_buf(int gpu, unsigned long *inode)
{
    struct drm_panfrost_create_bo bo = {.size = 128 * 128 * 4, .flags = PANFROST_BO_NOEXEC};
    if (ioctl(gpu, DRM_IOCTL_PANFROST_CREATE_BO, &bo)) fail("CREATE_BO");
    struct drm_prime_handle prime = {.handle = bo.handle, .flags = DRM_CLOEXEC | DRM_RDWR};
    if (ioctl(gpu, DRM_IOCTL_PRIME_HANDLE_TO_FD, &prime)) fail("HANDLE_TO_FD");
    struct stat st;
    if (fstat(prime.fd, &st)) fail("fstat");
    *inode = st.st_ino;
    release(gpu, bo.handle);
    return prime.fd;
}
static int exists(unsigned long inode)
{
    char path[128];
    snprintf(path, sizeof(path), "/sys/kernel/dmabuf/buffers/%lu/size", inode);
    if (access(path, F_OK) == 0) return 1;
    if (errno != ENOENT) fail("dmabuf sysfs");
    return 0;
}
static void check_visible(unsigned long inode)
{
    for (int i = 0; i < 50; i++) {
        if (exists(inode)) return;
        usleep(2000);
    }
    fprintf(stderr, "DMA-BUF %lu not visible in sysfs\n", inode);
    exit(2);
}
static int count_live(unsigned long *inodes, int n)
{
    usleep(150000);
    int ret = 0;
    for (int i = 0; i < n; i++) ret += exists(inodes[i]);
    return ret;
}
static void direct(int gpu, const char *path)
{
    int kms = open_drm(path, "rockchip");
    unsigned long inode;
    struct drm_prime_handle req = {.fd = export_buf(gpu, &inode)};
    check_visible(inode);
    if (ioctl(kms, DRM_IOCTL_PRIME_FD_TO_HANDLE, &req)) fail("FD_TO_HANDLE");
    close(req.fd);
    struct drm_mode_destroy_dumb dd = {.handle = req.handle};
    int rc = ioctl(kms, DRM_IOCTL_MODE_DESTROY_DUMB, &dd);
    int err = rc ? errno : 0;
    printf("%s inode=%lu DESTROY_DUMB=%d errno=%d live=%d", path, inode, rc, err, count_live(&inode, 1));
    if (rc) {
        release(kms, req.handle);
        printf(" GEM_CLOSE=0 live=%d", count_live(&inode, 1));
    }
    puts("");
    close(kms);
    if (err && err != EACCES) exit(2);
}
// Exercise a real DRI3 client: send pixel buffers to a *separate* Xwayland
// and check the inode after freeing each pixmap and closing the connection.
static int dri3_test(int gpu)
{
    int screen;
    xcb_connection_t *conn = xcb_connect(NULL, &screen);
    if (xcb_connection_has_error(conn)) return 2;
    xcb_screen_iterator_t iter = xcb_setup_roots_iterator(xcb_get_setup(conn));
    while (screen-- > 0 && iter.rem) xcb_screen_next(&iter);
    if (!iter.rem) return 2;
    xcb_dri3_query_version_reply_t *v = xcb_dri3_query_version_reply(
        conn, xcb_dri3_query_version(conn, 1, 0), NULL);
    if (!v || v->major_version < 1) return 2;
    free(v);
    unsigned long inodes[N];
    for (int i = 0; i < N; i++) {
        int fd = export_buf(gpu, &inodes[i]);
        check_visible(inodes[i]);
        xcb_pixmap_t pix = xcb_generate_id(conn);
        // XCB owns fd after this request.
        xcb_void_cookie_t create = xcb_dri3_pixmap_from_buffer_checked(
            conn, pix, iter.data->root, 65536, 128, 128, 512, 24, 32, fd);
        if (xcb_request_check(conn, create) || !exists(inodes[i])) {
            fprintf(stderr, "DRI3 pixmap not imported\n");
            return 2;
        }
        if (xcb_request_check(conn, xcb_free_pixmap_checked(conn, pix))) return 2;
    }
    xcb_disconnect(conn);
    close(gpu);
    int live = count_live(inodes, N);
    printf("DRI3: %d/%d live after FreePixmap and client disconnect\n", live, N);
    return live ? 1 : 0;
}

int main(int argc, char **argv)
{
    setbuf(stdout, NULL);
    int gpu = open_drm(DRI "fde60000.gpu-render", "panfrost");
    if (argc == 2 && !strcmp(argv[1], "dri3")) return dri3_test(gpu);
    if (argc == 1) {
        direct(gpu, DRI "display-subsystem-card");
        direct(gpu, DRI "display-subsystem-render");
        close(gpu);
        return 0;
    }
    if (argc != 2 || (strcmp(argv[1], "render") && strcmp(argv[1], "card"))) return 2;
    int kms = open_drm(!strcmp(argv[1], "render") ? DRI "display-subsystem-render" : DRI "display-subsystem-card", "rockchip");
    struct gbm_device *gbm = gbm_create_device(kms);
    if (!gbm) fail("gbm_create_device");
    unsigned long inodes[N];
    for (int i = 0; i < N; i++) {
        struct gbm_import_fd_data data = {.fd = export_buf(gpu, &inodes[i]), .width = 128, .height = 128, .stride = 512, .format = GBM_FORMAT_XRGB8888};
        check_visible(inodes[i]);
        struct gbm_bo *bo = gbm_bo_import(gbm, GBM_BO_IMPORT_FD, &data, GBM_BO_USE_RENDERING);
        if (!bo) fail("gbm_bo_import");
        close(data.fd);
        gbm_bo_destroy(bo);
    }
    close(gpu);
    int live = count_live(inodes, N);
    printf("gbm %s: %d/%d still live after gbm_bo_destroy", argv[1], live, N);
    gbm_device_destroy(gbm);
    close(kms);
    int left = count_live(inodes, N);
    printf(", %d/%d after closing device\n", left, N);
    return left ? 2 : (live ? 1 : 0);
}
