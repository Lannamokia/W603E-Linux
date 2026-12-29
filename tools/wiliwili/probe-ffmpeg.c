/* Inspect the exact object resolved for wiliwili, inside its Flatpak.
 * No DT_NEEDED on FFmpeg: report missing symbols rather than failing at startup. */
#define _GNU_SOURCE
#include <dlfcn.h>
#include <link.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <libavcodec/bsf.h>

static const char abi[] = "LIBAVCODEC_62";
static const char *const required[] = {
    "avcodec_open2", "av_bsf_get_by_name", "av_bsf_alloc", "av_bsf_init",
    "av_bsf_free", "avcodec_parameters_from_context"
};

int main(int argc, char **argv)
{
    if (argc != 2 || argv[1][0] != '/') return EXIT_FAILURE;
    void *codec = dlopen(argv[1], RTLD_NOW | RTLD_LOCAL);
    if (!codec) {
        fprintf(stderr, "dlopen: %s\n", dlerror());
        return EXIT_FAILURE;
    }
    struct link_map *object;
    if (dlinfo(codec, RTLD_DI_LINKMAP, &object) != 0) {
        fprintf(stderr, "dlinfo: %s\n", dlerror());
        return EXIT_FAILURE;
    }
    /* Some loaders accept an unversioned object for a versioned lookup. */
    int versioned = 0;
    for (const ElfW(Dyn) *d = object->l_ld; d->d_tag != DT_NULL; ++d)
        if (d->d_tag == DT_VERDEF) versioned = 1;

    __typeof__(&av_bsf_get_by_name) get_filter = NULL;
    const size_t count = sizeof(required) / sizeof(*required);
    int failed = 0;
    for (size_t i = 0; i < count; ++i) {
        void *fn = dlvsym(codec, required[i], abi);
        Dl_info info;
        void *owner = NULL, *sym = NULL;
        /* dlvsym(handle, ...) also searches dependencies. Don't count a
         * wrapper or a function from another FFmpeg build as a match. */
        if (!versioned || !fn || !dladdr1(fn, &info, &owner, RTLD_DL_LINKMAP) ||
            owner != object || !dladdr1(fn, &info, &sym, RTLD_DL_SYMENT) ||
            !sym || ELF64_ST_TYPE(((ElfW(Sym) *)sym)->st_info) != STT_FUNC) {
            fprintf(stderr, "%s: missing function %s@%s\n", argv[1], required[i], abi);
            failed = 1;
        } else if (!strcmp(required[i], "av_bsf_get_by_name")) {
            get_filter = fn;
        }
    }
    if (failed || !get_filter) return EXIT_FAILURE;
    if (!get_filter("hevc_mp4toannexb")) {
        fprintf(stderr, "%s: missing BSF hevc_mp4toannexb\n", argv[1]);
        return EXIT_FAILURE;
    }
    printf("OK: %s — %zu/%zu %s, hevc_mp4toannexb\n", argv[1], count, count, abi);
    return EXIT_SUCCESS;
}
