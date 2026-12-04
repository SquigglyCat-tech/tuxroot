/* ==========================================================================
 *  tuxsplash -- TuxRoot Linux framebuffer boot-splash animator
 * --------------------------------------------------------------------------
 *  Plays a sequence of 24/32-bit BMP frames (the TuxRoot logo with a
 *  filling progress bar) on /dev/fb0 until:
 *      - /run/tuxroot-splash-stop appears, or
 *      - the process receives SIGTERM/SIGINT.
 *
 *  Usage:  tuxsplash <frames-dir> [interval-ms]
 *
 *  Exits quietly (status 0) when there is no framebuffer or no frames, so
 *  serial-only / headless boots are unaffected.
 *
 *  Build:  gcc -O2 -static -Wall -o tuxsplash tuxsplash.c
 * ========================================================================== */

#define _POSIX_C_SOURCE 200809L
#include <dirent.h>
#include <errno.h>
#include <fcntl.h>
#include <linux/fb.h>
#include <signal.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/ioctl.h>
#include <sys/mman.h>
#include <sys/stat.h>
#include <time.h>
#include <unistd.h>

#define STOP_FILE   "/run/tuxroot-splash-stop"
#define MAX_FRAMES  64

static volatile sig_atomic_t stop_flag = 0;
static void on_term(int sig) { (void)sig; stop_flag = 1; }

typedef struct {
    unsigned char *data;   /* raw pixel rows, bottom-up as stored in file */
    int w, h;
    int bpp;               /* 24 or 32 */
    int stride;            /* bytes per row (4-byte aligned) */
} bmp_t;

static bmp_t *bmp_load(const char *path)
{
    FILE *f = fopen(path, "rb");
    if (!f) return NULL;

    unsigned char hdr[54];
    if (fread(hdr, 1, 14, f) != 14 || hdr[0] != 'B' || hdr[1] != 'M') {
        fclose(f); return NULL;
    }
    uint32_t dataoff = (uint32_t)hdr[10]        | ((uint32_t)hdr[11] << 8) |
                       ((uint32_t)hdr[12] << 16) | ((uint32_t)hdr[13] << 24);
    if (fseek(f, 14, SEEK_SET) || fread(hdr + 14, 1, 40, f) != 40) {
        fclose(f); return NULL;
    }
    uint32_t hsz  = (uint32_t)hdr[14]        | ((uint32_t)hdr[15] << 8) |
                    ((uint32_t)hdr[16] << 16) | ((uint32_t)hdr[17] << 24);
    int32_t  w    = (int32_t)((uint32_t)hdr[18]        | ((uint32_t)hdr[19] << 8) |
                    ((uint32_t)hdr[20] << 16) | ((uint32_t)hdr[21] << 24));
    int32_t  h    = (int32_t)((uint32_t)hdr[22]        | ((uint32_t)hdr[23] << 8) |
                    ((uint32_t)hdr[24] << 16) | ((uint32_t)hdr[25] << 24));
    uint16_t bpp  = (uint16_t)((uint32_t)hdr[28]       | ((uint32_t)hdr[29] << 8));
    uint32_t comp = (uint32_t)hdr[30]        | ((uint32_t)hdr[31] << 8) |
                    ((uint32_t)hdr[32] << 16) | ((uint32_t)hdr[33] << 24);

    int bottomup = h > 0;
    int height = bottomup ? h : -h;
    /* accept BITMAPINFOHEADER (40) and the V4/V5 variants (64/124) --
     * width/height/bpp/compression live at the same offsets in all of
     * them, and the pixel-data offset is read from the file header. */
    if (hsz < 40 || hsz > 124 || comp != 0 || (bpp != 24 && bpp != 32) ||
        w <= 0 || h == 0 || w > 4096 || height > 4096) {
        fclose(f); return NULL;
    }

    bmp_t *b = calloc(1, sizeof(*b));
    if (!b) { fclose(f); return NULL; }
    b->w = w; b->h = height; b->bpp = bpp;
    b->stride = ((w * bpp + 31) / 32) * 4;
    b->data = malloc((size_t)b->stride * height);
    if (!b->data) { free(b); fclose(f); return NULL; }

    if (fseek(f, dataoff, SEEK_SET)) { free(b->data); free(b); fclose(f); return NULL; }
    for (int y = 0; y < height; y++) {
        if (fread(b->data + (size_t)y * b->stride, 1, b->stride, f) != (size_t)b->stride) {
            /* tolerate truncated last row (padding) */
            if (y != height - 1) { free(b->data); free(b); fclose(f); return NULL; }
            break;
        }
    }
    fclose(f);
    if (bottomup) {
        /* BMP stores rows bottom-up; flip in place so data is top-down
         * (fb_blit maps stored row 0 to the top of the screen) */
        for (int y = 0; y < height / 2; y++) {
            unsigned char *a = b->data + (size_t)y * b->stride;
            unsigned char *c = b->data + (size_t)(height - 1 - y) * b->stride;
            for (int i = 0; i < b->stride; i++) {
                unsigned char t = a[i]; a[i] = c[i]; c[i] = t;
            }
        }
    }
    return b;
}

/* Pack RGB888 into the framebuffer pixel format described by var screeninfo. */
static uint32_t pack_pixel(const struct fb_var_screeninfo *v,
                           unsigned r, unsigned g, unsigned b)
{
    uint32_t c = 0;
    if (v->red.length)   c |= (r >> (8 - v->red.length))   << v->red.offset;
    if (v->green.length) c |= (g >> (8 - v->green.length)) << v->green.offset;
    if (v->blue.length)  c |= (b >> (8 - v->blue.length))  << v->blue.offset;
    return c;
}

static void fb_blit(void *map, const struct fb_var_screeninfo *v,
                    const struct fb_fix_screeninfo *fx, const bmp_t *bm)
{
    if (v->bits_per_pixel != 16 && v->bits_per_pixel != 24 && v->bits_per_pixel != 32)
        return;
    int bytes_pp = v->bits_per_pixel / 8;

    /* nearest-neighbour scale the frame to fill the framebuffer --
     * keeps the splash correct at 640x480, 800x600, 1024x768, ... */
    for (int y = 0; y < (int)v->yres; y++) {
        int sy = (int)((int64_t)y * bm->h / v->yres);
        if (sy >= bm->h) sy = bm->h - 1;
        for (int x = 0; x < (int)v->xres; x++) {
            int sx = (int)((int64_t)x * bm->w / v->xres);
            if (sx >= bm->w) sx = bm->w - 1;
            const unsigned char *px = bm->data + (size_t)sy * bm->stride + (size_t)sx * (bm->bpp / 8);
            unsigned b = px[0], g = px[1], r = px[2];       /* BMP stores BGR(A) */
            unsigned char *dst = (unsigned char *)map +
                                 (size_t)y * fx->line_length +
                                 (size_t)x * bytes_pp;
            if (v->bits_per_pixel == 32) {
                uint32_t c = pack_pixel(v, r, g, b);
                memcpy(dst, &c, 4);
            } else if (v->bits_per_pixel == 16) {
                uint32_t c = pack_pixel(v, r, g, b);
                uint16_t c16 = (uint16_t)c;
                memcpy(dst, &c16, 2);
            } else { /* 24 */
                uint32_t c = pack_pixel(v, r, g, b);
                dst[0] = (unsigned char)(c & 0xff);
                dst[1] = (unsigned char)((c >> 8) & 0xff);
                dst[2] = (unsigned char)((c >> 16) & 0xff);
            }
        }
    }
}

static int cmp_strp(const void *a, const void *b)
{
    return strcmp(*(const char *const *)a, *(const char *const *)b);
}

int main(int argc, char **argv)
{
    if (argc < 2) {
        fprintf(stderr, "usage: %s <frames-dir> [interval-ms]\n", argv[0]);
        return 2;
    }
    const char *dir = argv[1];
    long interval_ms = (argc > 2) ? atol(argv[2]) : 150;
    if (interval_ms < 20) interval_ms = 20;

    signal(SIGTERM, on_term);
    signal(SIGINT, on_term);
    signal(SIGPIPE, SIG_IGN);

    /* collect frames (frame-NN.bmp sorts naturally by name) */
    DIR *d = opendir(dir);
    if (!d) return 0;
    char *names[MAX_FRAMES];
    int n = 0;
    struct dirent *de;
    while ((de = readdir(d)) && n < MAX_FRAMES) {
        size_t l = strlen(de->d_name);
        if (l > 4 && !strcmp(de->d_name + l - 4, ".bmp"))
            names[n++] = strdup(de->d_name);
    }
    closedir(d);
    if (n == 0) { for (int i = 0; i < n; i++) free(names[i]); return 0; }
    qsort(names, n, sizeof(names[0]), cmp_strp);

    /* framebuffer */
    int fbfd = open("/dev/fb0", O_RDWR);
    if (fbfd < 0) goto done;
    struct fb_var_screeninfo v;
    struct fb_fix_screeninfo fx;
    if (ioctl(fbfd, FBIOGET_VSCREENINFO, &v) || ioctl(fbfd, FBIOGET_FSCREENINFO, &fx))
        goto closefb;
    size_t maps_size = (size_t)fx.smem_len;
    void *map = mmap(NULL, maps_size, PROT_READ | PROT_WRITE, MAP_SHARED, fbfd, 0);
    if (map == MAP_FAILED) goto closefb;

    /* load + play */
    bmp_t *frames[MAX_FRAMES] = {0};
    int loaded = 0;
    for (int i = 0; i < n; i++) {
        char path[512];
        snprintf(path, sizeof(path), "%s/%s", dir, names[i]);
        frames[loaded] = bmp_load(path);
        if (frames[loaded]) loaded++;
    }
    if (loaded > 0) {
        struct timespec ts;
        ts.tv_sec = interval_ms / 1000;
        ts.tv_nsec = (interval_ms % 1000) * 1000000L;
        /* run while the stop file is ABSENT (access() != 0) and no signal arrived */
        for (int i = 0; !stop_flag && access(STOP_FILE, F_OK) != 0; i = (i + 1) % loaded) {
            fb_blit(map, &v, &fx, frames[i]);
            nanosleep(&ts, NULL);
        }
    }
    for (int i = 0; i < loaded; i++) { free(frames[i]->data); free(frames[i]); }

    munmap(map, maps_size);
closefb:
    close(fbfd);
done:
    for (int i = 0; i < n; i++) free(names[i]);
    return 0;
}
