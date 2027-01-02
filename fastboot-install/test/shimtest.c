/* Plays Android's camera service against the camera library on a PC, with a stand-in driver and made-up pictures.
 * It applies the camera service's own limits: a frame bigger than width x height x 3 is refused. Run it with run-camera-test.sh. */
#include "camera_atomisp_shim.c"
#include <errno.h>
#include <assert.h>
#undef pthread_mutex_lock
#undef pthread_mutex_unlock
#include <pthread.h>
extern long syscall(long, ...); extern void *mmap64(void *, size_t, int, int, int, off_t);
int *__errno(void) { return __errno_location(); }
int __android_log_print(int p, const char *t, const char *f, ...) { va_list a; va_start(a, f); vprintf(f, a); va_end(a); puts(""); return 0; }
static const char *D; static int cam_in, cur_w, cur_h;
static uint32_t W[2] = { 1920, 1616 }, H[2] = { 1080, 1208 }, B[2] = { 1920, 1664 }, Z[2] = { 3112960, 3018752 };
static int m_open(const char *p, int fl, ...) { char b[300]; if (strcmp(p, "/dev/video0")) return -1; snprintf(b, sizeof b, "%s/cam%d.yuv", D, cam_in); int (*o)(const char *, int, ...) = dlsym(RTLD_NEXT, "open"); return o(b, 2); }
/* The driver's rules: a new size only without buffers, the full size only in still mode, and then a single picture. */
#define FZ 11907072u
static int run_mode, full, bufs, queued, streaming, given, switches, fail_full, fail_frame, fail_back;
static int m_ioctl(int fd, int r, ...) {
	va_list a; va_start(a, r); void *p = va_arg(a, void *); va_end(a); uint32_t q = r; errno = EINVAL;
	if (q == (uint32_t)VIDIOC_S_INPUT) { assert(*(int *)p == cam_in); return 0; }
	if (q == (uint32_t)VIDIOC_ENUM_FRAMESIZES) { struct v4l2_frmsizeenum *s = p; if (s->pixel_format != V4L2_PIX_FMT_YUV420 || s->index > (uint32_t)cam_in) return -1; s->type = 1; int big = cam_in && !s->index; /* the rear sensor lists its full size first */ s->discrete.width = big ? 3248 : W[cam_in]; s->discrete.height = big ? 2432 : H[cam_in]; return 0; }
	if (q == (uint32_t)VIDIOC_S_FMT || q == (uint32_t)VIDIOC_G_FMT || q == (uint32_t)VIDIOC_TRY_FMT) { struct v4l2_format *f = p;
		if (q == (uint32_t)VIDIOC_S_FMT) { assert(!bufs && !streaming); if (fail_back && full) { fail_back--; return -1; } }
		if (q == (uint32_t)VIDIOC_S_FMT && f->fmt.pix.width == 3248) { assert(cam_in == 1 && run_mode == 2 && f->fmt.pix.height == 2432); if (fail_full) return -1; full = 1; switches++; f->fmt.pix.bytesperline = 3264; f->fmt.pix.sizeimage = FZ; return 0; }
		if (q != (uint32_t)VIDIOC_G_FMT) assert(f->fmt.pix.width == W[cam_in] && f->fmt.pix.height == H[cam_in] && f->fmt.pix.pixelformat == V4L2_PIX_FMT_YUV420);
		full = 0; f->fmt.pix.width = W[cam_in]; f->fmt.pix.height = H[cam_in]; f->fmt.pix.pixelformat = V4L2_PIX_FMT_YUV420; f->fmt.pix.bytesperline = B[cam_in]; f->fmt.pix.sizeimage = Z[cam_in]; return 0; }
	if (q == (uint32_t)VIDIOC_S_CTRL) { struct v4l2_control *k = p; if (k->id == V4L2_CID_RUN_MODE) run_mode = k->value; return 0; }
	if (q == (uint32_t)VIDIOC_REQBUFS) { assert(!streaming); bufs = ((struct v4l2_requestbuffers *)p)->count; queued = 0; return 0; }
	if (q == (uint32_t)VIDIOC_QUERYBUF) { assert(((struct v4l2_buffer *)p)->index < (uint32_t)bufs); return 0; }
	if (q == (uint32_t)VIDIOC_QBUF) { assert(queued < bufs); queued++; return 0; }
	if (q == (uint32_t)VIDIOC_STREAMON) { assert(bufs && queued == bufs); streaming = 1; given = 0; return 0; }
	if (q == (uint32_t)VIDIOC_STREAMOFF) { streaming = queued = 0; return 0; }
	if (q == (uint32_t)VIDIOC_DQBUF) { struct v4l2_buffer *b = p; if (full && (fail_frame || given)) return -1; if (bufs) { assert(queued); queued--; } given++; b->index = 0; b->bytesused = full ? FZ : Z[cam_in]; b->m.offset = full ? Z[1] : 0; return 0; }
	return -1;
}
static int maps, unmaps; static void *lastmap;
static void *m_mmap(void *a, size_t l, int p, int f, int fd, off_t o) { if (fd >= 0) { assert(l == (o ? FZ : Z[cam_in])); maps++; } void *r = mmap64(a, l, p, f, fd, o); if (fd >= 0) lastmap = r; return r; }
static int m_munmap(void *a, size_t l) { if (a == lastmap) { assert(l == Z[cam_in] || l == FZ); unmaps++; } return syscall(11, a, l); }
static int have_ts = 1, ts = 1, pen;	/* does the tablet have the keyboard; is the keyboard / the pen in use */
static int x91, ready;
static ANDROID_DIR *m_opendir(const char *p)
{
	if (x91) {
		if (!strcmp(p, "/sys/class/leds/ybwmi::kbd_backlight")) return ready ? (void *)D : NULL;
		if (!strcmp(p, "/sys/bus/i2c/devices/i2c-GDIX1001:00")) return have_ts ? (void *)D : NULL;
		if (!strcmp(p, "/sys/bus/i2c/devices/i2c-WCOM0019:00")) return (void *)D;
		if (!strcmp(p, "/sys/bus/i2c/devices/i2c-GDIX1001:00/driver")) return ts ? (void *)D : NULL;
		if (!strcmp(p, "/sys/bus/i2c/devices/i2c-WCOM0019:00/driver")) return pen ? (void *)D : NULL;
		return NULL;
	}
	if (!strcmp(p, "/sys/bus/i2c/devices/i2c-goodix_ts")) return have_ts ? (void *)D : NULL;
	if (!strcmp(p, "/sys/bus/i2c/devices/i2c-goodix_ts/driver")) return ts ? (void *)D : NULL;
	if (!strcmp(p, "/sys/bus/i2c/devices/i2c-wacom/driver")) return pen ? (void *)D : NULL;
	return NULL;
}
static int m_closedir(ANDROID_DIR *d) { assert((void *)d == (void *)D); return 0; }
static int turned(const uint8_t *a, const uint8_t *b, int w, int h) { for (int i = 0; i < w * h; i++) if (a[i] != b[w * h - 1 - i]) return 0; return 1; }
static void make_frame(int cam)	/* light from left to right, plus a pattern */
{
	char b[300]; snprintf(b, sizeof b, "%s/cam%d.yuv", D, cam); FILE *f = fopen(b, "wb"); assert(f);
	for (uint32_t i = 0; i < Z[cam]; i++) { uint32_t x = i % B[cam], y = i / B[cam]; fputc(y < H[cam] ? 40 + x * 150 / B[cam] + ((x / 40 + y / 40) & 1) * 20 : 128, f); }
	/* behind it, the full-size picture: light from right to left, with stripes 8 pixels apart that no smaller size can show at the same place */
	if (cam) for (uint32_t i = 0; i < FZ; i++) { uint32_t x = i % 3264, y = i / 3264; fputc(y < 2432 ? 190 - x * 100 / 3264 - ((x / 4) & 1) * 30 : 128, f); }
	fclose(f);
}
static int intent = 1;
static int m_find(void *m, uint32_t tag, meta_entry_t *e) { static uint8_t v; if (tag != 0x1000d && tag != 0x10005) return -1; v = intent; e->count = tag == 0x1000d ? 1 : 2; e->data.u8 = &v; return 0; }
static void *give_back(void *a) { usleep(100000); struct v4l2_buffer b = { .index = 0, .type = V4L2_BUF_TYPE_VIDEO_CAPTURE, .memory = V4L2_MEMORY_MMAP }; assert(!ioctl(*(int *)a, (int)VIDIOC_QBUF, &b)); return NULL; }
/* One request, as the camera service handles it. Returns 1 if the full-size picture came out, 0 if it was the live one. */
static int request(int fd, int what, uint8_t *o)
{
	size_t ys = BIG_W * BIG_H; meta_entry_t e; intent = what; assert(!find_camera_metadata_entry(NULL, 0x10005, &e) && e.count == 2);
	struct v4l2_buffer b = { .type = V4L2_BUF_TYPE_VIDEO_CAPTURE, .memory = V4L2_MEMORY_MMAP }; assert(!ioctl(fd, (int)VIDIOC_DQBUF, &b) && !full && streaming && run_mode == 3);
	uint8_t *map = mmap(0, b.bytesused, PROT_READ, MAP_SHARED, fd, b.m.offset); assert(map != MAP_FAILED); memset(o, 0, ys * 3 / 2);
	assert(!MJPGToI420(map, b.bytesused, o, BIG_W, o + ys, BIG_W / 2, o + ys * 5 / 4, BIG_W / 2, BIG_W, BIG_H, BIG_W, BIG_H) && !munmap(map, b.bytesused) && !ioctl(fd, (int)VIDIOC_QBUF, &b));
	for (size_t i = 0; i < 4096; i++) assert(o[ys * 3 / 2 + i] == 0xA5);
	const uint8_t *r = o + BIG_W * 1200; long left = 0, right = 0; for (int i = 0; i < 400; i++) { left += r[40 + i]; right += r[2760 + i]; }
	if (ts ? left < right : left > right) return 0;
	if (ts) for (int x = 100; x < 3100; x++) { int s = x + 24; if (s % 4 == 1) assert(((s / 4) & 1) ? r[x] + 10 < r[x + 4] : r[x] > r[x + 4] + 10); }	/* stripes exactly where they were: only cut, not scaled */
	return 1;
}
static void photos(int fd)
{
	size_t ys = BIG_W * BIG_H; uint8_t *o = malloc(ys * 3 / 2 + 4096), *t = malloc(ys * 3 / 2 + 4096); memset(o, 0xA5, ys * 3 / 2 + 4096); memset(t, 0xA5, ys * 3 / 2 + 4096); pthread_t th;
	struct v4l2_format f = { .type = V4L2_BUF_TYPE_VIDEO_CAPTURE }; f.fmt.pix.width = BIG_W; f.fmt.pix.height = BIG_H; f.fmt.pix.pixelformat = V4L2_PIX_FMT_MJPEG; assert(!ioctl(fd, (int)VIDIOC_S_FMT, &f));
	struct v4l2_requestbuffers rb = { .count = 4, .type = f.type, .memory = V4L2_MEMORY_MMAP }; assert(!ioctl(fd, (int)VIDIOC_REQBUFS, &rb)); int on = f.type;
	for (int i = 0; i < 4; i++) { struct v4l2_buffer b = { .index = i, .type = f.type, .memory = V4L2_MEMORY_MMAP }; assert(!ioctl(fd, (int)VIDIOC_QBUF, &b)); }
	assert(!ioctl(fd, (int)VIDIOC_STREAMON, &on)); switches = 0;
	assert(!request(fd, 1, o) && !request(fd, 3, o) && !request(fd, 4, o) && !switches); puts("live picture, video and video snapshot do not switch: ok");
	assert(request(fd, 2, o) && switches == 1 && !request(fd, 1, t) && switches == 1); puts("photo is full size, next frame is live again: ok");
	assert(request(fd, 2, o) && request(fd, 2, o) && switches == 3); puts("photos in a row: ok");
	ts = 0; assert(request(fd, 2, t) && turned(o, t, BIG_W, BIG_H) && turned(o + ys, t + ys, BIG_W / 2, BIG_H / 2)); ts = 1; puts("photo with the keyboard folded back is turned: ok");
	{ struct v4l2_buffer b = { .type = f.type, .memory = V4L2_MEMORY_MMAP }; assert(!ioctl(fd, (int)VIDIOC_DQBUF, &b)); pthread_create(&th, NULL, give_back, &fd); assert(request(fd, 2, o)); pthread_join(th, NULL); puts("waits while Android still has a frame: ok");
	  assert(!ioctl(fd, (int)VIDIOC_DQBUF, &b)); int n = switches; assert(!request(fd, 2, o) && switches == n); assert(!ioctl(fd, (int)VIDIOC_QBUF, &b)); puts("frame never given back, live picture instead: ok"); }
	fail_full = 1; assert(!request(fd, 2, o)); fail_full = 0; puts("full size refused, live picture instead: ok");
	fail_frame = 1; assert(!request(fd, 2, o)); fail_frame = 0; puts("no full-size frame, live picture instead: ok");
	fail_back = 2; assert(request(fd, 2, o) && !fail_back); puts("switching back works at the third try: ok");
	assert(request(fd, 2, o) && !request(fd, 1, o)); assert(!ioctl(fd, (int)VIDIOC_STREAMOFF, &on)); rb.count = 0; assert(!ioctl(fd, (int)VIDIOC_REQBUFS, &rb)); free(o); free(t);
}
int main(int c, char **v)
{
	D = v[1]; make_frame(0); make_frame(1); init_syms(); real_open = m_open; real_open_2 = NULL; real_ioctl = m_ioctl; real_mmap = m_mmap; real_munmap = m_munmap; real_opendir = m_opendir; real_closedir = m_closedir; real_find_meta = m_find;
	for (cam_in = 0; cam_in < 2; cam_in++) {
		int fd = open(cam_in ? "/dev/video0" : "/dev/video1", 2); assert(fd >= 0); uint32_t sz[20][2]; int n = 0;
		for (struct v4l2_frmsizeenum s = { .pixel_format = V4L2_PIX_FMT_MJPEG }; !ioctl(fd, (int)VIDIOC_ENUM_FRAMESIZES, &s); s.index++) {
			assert(s.pixel_format == V4L2_PIX_FMT_MJPEG && n < 20); sz[n][0] = s.discrete.width; sz[n++][1] = s.discrete.height;
			struct v4l2_frmivalenum i = { .pixel_format = V4L2_PIX_FMT_MJPEG, .width = s.discrete.width, .height = s.discrete.height };
			assert(!ioctl(fd, (int)VIDIOC_ENUM_FRAMEINTERVALS, &i) && i.discrete.denominator == 30 && i.width == s.discrete.width); i.index = 1; assert(ioctl(fd, (int)VIDIOC_ENUM_FRAMEINTERVALS, &i) < 0);
		}
		assert(n == (cam_in ? 13 : 12) && sz[0][0] == (cam_in ? BIG_W : 1920) && sz[0][1] == (cam_in ? BIG_H : 1080));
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
			uint8_t *o2 = malloc(ys * 3 / 2 + 4096); memset(o2, 0xA5, ys * 3 / 2 + 4096);
			for (int state = 0; state < 11; state++) {	/* keyboard, pen, folded back, a tablet without this keyboard, keyboard again */
				x91 = state >= 5; ready = state != 10;
				int pos = ready ? state % 5 : 2;
				have_ts = pos != 3; ts = pos == 0 || pos == 4; pen = pos == 1;
				uint8_t *map = mmap(0, Z[cam_in] < most ? Z[cam_in] : most, PROT_READ, MAP_SHARED, fd, 0); assert(map != MAP_FAILED); maps--;
				assert(!MJPGToI420(map, most, o2, w, o2 + ys, w / 2, o2 + ys * 5 / 4, w / 2, w, h, w, h)); assert(!munmap(map, most)); unmaps--;
				if (cam_in && ready && pos == 2) assert(turned(o, o2, w, h) && turned(o + ys, o2 + ys, w / 2, h / 2) && turned(o + ys * 5 / 4, o2 + ys * 5 / 4, w / 2, h / 2) && memcmp(o, o2, ys));
				else assert(!memcmp(o, o2, ys * 3 / 2));
				for (int i = 0; i < 4096; i++) assert(o2[ys * 3 / 2 + i] == 0xA5);
			}
			have_ts = ts = 1; pen = x91 = 0; free(o2);
			for (int i = 0; i < 4096; i++) assert(o[ys * 3 / 2 + i] == 0xA5);
			char b[300]; snprintf(b, sizeof b, "%s/out-%d-%ux%u.yuv", D, cam_in, w, h); FILE *F = fopen(b, "wb"); fwrite(o, 1, ys * 3 / 2, F); fclose(F); free(o);
		}
		assert(maps == unmaps && maps == n * 12); if (cam_in) photos(fd); assert(maps == unmaps); maps = unmaps = 0; printf("camera %d: %d sizes ok\n", cam_in, n); close(fd);
	}
	puts("ALL PASS"); return 0;
}