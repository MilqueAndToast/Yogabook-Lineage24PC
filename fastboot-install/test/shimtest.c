/* Plays Android's camera service against the camera library on a PC, with a stand-in driver and made-up pictures.
 * It applies the camera service's own limits: a frame bigger than width x height x 3 is refused. Run it with run-camera-test.sh. */
#include "camera_atomisp_shim.c"
#include <errno.h>
#include <assert.h>
extern long syscall(long, ...); extern void *mmap64(void *, size_t, int, int, int, off_t);
int *__errno(void) { return __errno_location(); }
int __android_log_print(int p, const char *t, const char *f, ...) { va_list a; va_start(a, f); vprintf(f, a); va_end(a); puts(""); return 0; }
static const char *D; static int cam_in, cur_w, cur_h;
static uint32_t W[2] = { 1920, 1616 }, H[2] = { 1080, 1208 }, B[2] = { 1920, 1664 }, Z[2] = { 3112960, 3018752 };
static int m_open(const char *p, int fl, ...) { char b[300]; if (strcmp(p, "/dev/video0")) return -1; snprintf(b, sizeof b, "%s/cam%d.yuv", D, cam_in); int (*o)(const char *, int, ...) = dlsym(RTLD_NEXT, "open"); return o(b, 2); }
static int m_ioctl(int fd, int r, ...) {
	va_list a; va_start(a, r); void *p = va_arg(a, void *); va_end(a); uint32_t q = r; errno = EINVAL;
	if (q == (uint32_t)VIDIOC_S_INPUT) { assert(*(int *)p == cam_in); return 0; }
	if (q == (uint32_t)VIDIOC_ENUM_FRAMESIZES) { struct v4l2_frmsizeenum *s = p; if (s->pixel_format != V4L2_PIX_FMT_YUV420 || s->index > (uint32_t)cam_in) return -1; s->type = 1; int big = cam_in && !s->index; /* the rear sensor lists its full size first */ s->discrete.width = big ? 3248 : W[cam_in]; s->discrete.height = big ? 2432 : H[cam_in]; return 0; }
	if (q == (uint32_t)VIDIOC_S_FMT || q == (uint32_t)VIDIOC_G_FMT || q == (uint32_t)VIDIOC_TRY_FMT) { struct v4l2_format *f = p; if (q != (uint32_t)VIDIOC_G_FMT) assert(f->fmt.pix.width == W[cam_in] && f->fmt.pix.height == H[cam_in] && f->fmt.pix.pixelformat == V4L2_PIX_FMT_YUV420);
		f->fmt.pix.width = W[cam_in]; f->fmt.pix.height = H[cam_in]; f->fmt.pix.pixelformat = V4L2_PIX_FMT_YUV420; f->fmt.pix.bytesperline = B[cam_in]; f->fmt.pix.sizeimage = Z[cam_in]; return 0; }
	if (q == (uint32_t)VIDIOC_DQBUF) { struct v4l2_buffer *b = p; b->index = 0; b->bytesused = Z[cam_in]; b->m.offset = 0; return 0; }
	return -1;
}
static int maps, unmaps; static void *lastmap;
static void *m_mmap(void *a, size_t l, int p, int f, int fd, off_t o) { if (fd >= 0) { assert(l == Z[cam_in]); maps++; } void *r = mmap64(a, l, p, f, fd, o); if (fd >= 0) lastmap = r; return r; }
static int m_munmap(void *a, size_t l) { if (a == lastmap) { assert(l == Z[cam_in]); unmaps++; } return syscall(11, a, l); }
static void make_frame(int cam)	/* light from left to right, plus a pattern */
{
	char b[300]; snprintf(b, sizeof b, "%s/cam%d.yuv", D, cam); FILE *f = fopen(b, "wb"); assert(f);
	for (uint32_t i = 0; i < Z[cam]; i++) { uint32_t x = i % B[cam], y = i / B[cam]; fputc(y < H[cam] ? 40 + x * 150 / B[cam] + ((x / 40 + y / 40) & 1) * 20 : 128, f); }
	fclose(f);
}
int main(int c, char **v)
{
	D = v[1]; make_frame(0); make_frame(1); init_syms(); real_open = m_open; real_open_2 = NULL; real_ioctl = m_ioctl; real_mmap = m_mmap; real_munmap = m_munmap;
	for (cam_in = 0; cam_in < 2; cam_in++) {
		int fd = open(cam_in ? "/dev/video0" : "/dev/video1", 2); assert(fd >= 0); uint32_t sz[20][2]; int n = 0;
		for (struct v4l2_frmsizeenum s = { .pixel_format = V4L2_PIX_FMT_MJPEG }; !ioctl(fd, (int)VIDIOC_ENUM_FRAMESIZES, &s); s.index++) {
			assert(s.pixel_format == V4L2_PIX_FMT_MJPEG && n < 20); sz[n][0] = s.discrete.width; sz[n++][1] = s.discrete.height;
			struct v4l2_frmivalenum i = { .pixel_format = V4L2_PIX_FMT_MJPEG, .width = s.discrete.width, .height = s.discrete.height };
			assert(!ioctl(fd, (int)VIDIOC_ENUM_FRAMEINTERVALS, &i) && i.discrete.denominator == 30 && i.width == s.discrete.width); i.index = 1; assert(ioctl(fd, (int)VIDIOC_ENUM_FRAMEINTERVALS, &i) < 0);
		}
		assert(n == (cam_in ? 12 : 12) && sz[0][0] == (cam_in ? 1600 : 1920) && sz[0][1] == (cam_in ? 1200 : 1080));
		for (int k = 1; k < n; k++) assert((size_t)sz[k][0] * sz[k][1] < (size_t)sz[k-1][0] * sz[k-1][1]);
		for (int k = 0; k < n; k++) {
			uint32_t w = sz[k][0], h = sz[k][1]; struct v4l2_format f = { .type = V4L2_BUF_TYPE_VIDEO_CAPTURE }, g = f;
			f.fmt.pix.width = w; f.fmt.pix.height = h; f.fmt.pix.pixelformat = V4L2_PIX_FMT_MJPEG;
			assert(!ioctl(fd, (int)VIDIOC_S_FMT, &f) && f.fmt.pix.width == w && f.fmt.pix.height == h && f.fmt.pix.pixelformat == V4L2_PIX_FMT_MJPEG && f.fmt.pix.sizeimage <= 3145728);
			uint32_t most = f.fmt.pix.sizeimage < w * h * 3 ? f.fmt.pix.sizeimage : w * h * 3; assert(most);	/* as in configureV4l2StreamLocked() */
			assert(!ioctl(fd, (int)VIDIOC_G_FMT, &g) && g.fmt.pix.width == w && g.fmt.pix.height == h);
			size_t ys = (size_t)w * h; uint8_t *o = malloc(ys * 3 / 2 + 4096); memset(o + ys * 3 / 2, 0xA5, 4096);
			for (int fr = 0; fr < 12; fr++) {
				struct v4l2_buffer b = { .type = V4L2_BUF_TYPE_VIDEO_CAPTURE, .memory = V4L2_MEMORY_MMAP };
				assert(!ioctl(fd, (int)VIDIOC_DQBUF, &b)); if (b.bytesused > most) { printf("REFUSED by Android: %ux%u, frame %u, most %u\n", w, h, b.bytesused, most); return 1; }
				uint8_t *map = mmap(0, b.bytesused, PROT_READ, MAP_SHARED, fd, b.m.offset); assert(map != MAP_FAILED);
				assert(!MJPGToI420(map, b.bytesused, o, w, o + ys, w / 2, o + ys * 5 / 4, w / 2, w, h, w, h)); assert(!munmap(map, b.bytesused));
			}
			for (int i = 0; i < 4096; i++) assert(o[ys * 3 / 2 + i] == 0xA5);
			char b[300]; snprintf(b, sizeof b, "%s/out-%d-%ux%u.yuv", D, cam_in, w, h); FILE *F = fopen(b, "wb"); fwrite(o, 1, ys * 3 / 2, F); fclose(F); free(o);
		}
		assert(maps == unmaps && maps == n * 12); maps = unmaps = 0; printf("camera %d: %d sizes ok\n", cam_in, n); close(fd);
	}
	puts("ALL PASS"); return 0;
}