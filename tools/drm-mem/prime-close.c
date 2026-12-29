// W603E / Mesa 26.1.6: renderonly imports PRIME handles on a Rockchip
// render node, then attempts MODE_DESTROY_DUMB there (EACCES). On this
// node CREATE_DUMB is forbidden too. Close only the imported GEM handle;
// do not change dumb buffers on primary nodes or any other driver.
#define _GNU_SOURCE
#include <dlfcn.h>
#include <drm/drm.h>
#include <errno.h>
#include <pthread.h>
#include <sys/stat.h>

static int (*next_ioctl)(int, unsigned long, void *);
static pthread_once_t once = PTHREAD_ONCE_INIT;

static void resolve_ioctl(void)
{
    next_ioctl = dlsym(RTLD_NEXT, "drmIoctl");
}

static int display_render_node(int fd)
{
    struct stat file, node;
    return fstat(fd, &file) == 0 && S_ISCHR(file.st_mode) &&
           stat("/dev/dri/by-path/platform-display-subsystem-render", &node) == 0 &&
           S_ISCHR(node.st_mode) && file.st_rdev == node.st_rdev;
}

int drmIoctl(int fd, unsigned long request, void *arg)
{
    int saved = errno;
    pthread_once(&once, resolve_ioctl);
    if (!next_ioctl) {
        errno = ENOSYS;
        return -1;
    }
    if (request == DRM_IOCTL_MODE_DESTROY_DUMB && arg && display_render_node(fd)) {
        const struct drm_mode_destroy_dumb *dumb = arg;
        struct drm_gem_close close = {.handle = dumb->handle};
        errno = saved;
        return next_ioctl(fd, DRM_IOCTL_GEM_CLOSE, &close);
    }
    errno = saved;
    return next_ioctl(fd, request, arg);
}
