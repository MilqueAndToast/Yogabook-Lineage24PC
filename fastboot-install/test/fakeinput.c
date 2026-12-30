// Test only: stand-ins for the tablet's keyboard surface (Goodix) and screen (HiDeep).
// "fakeinput short" = one round for the quick test; "fakeinput long" = repeat for the full Android test.
#define _GNU_SOURCE
#include <sched.h>
#include <sys/mount.h>
#include <sys/stat.h>
#include <stdio.h>
#include <string.h>
#include <unistd.h>
#include <fcntl.h>
#include <sys/ioctl.h>
#include <linux/uinput.h>
#define msleep(x) usleep((x)*1000)
#define strlcpy(d,s,n) snprintf(d,n,"%s",s)
#include <linux/input.h>

static int mk(const char *name, int ven, int prod, int ver, int press)
{
	int fd = open("/dev/uinput", O_RDWR), i;
	struct uinput_setup s;
	int ax[][2] = { {ABS_X,1199},{ABS_Y,1919},{ABS_MT_SLOT,9},{ABS_MT_TOUCH_MAJOR,255},{ABS_MT_POSITION_X,1199},
			{ABS_MT_POSITION_Y,1919},{ABS_MT_TRACKING_ID,65535},{ABS_MT_PRESSURE,65535} };
	if (fd < 0) { printf("no uinput\n"); return -1; }
	ioctl(fd, UI_SET_EVBIT, EV_KEY); ioctl(fd, UI_SET_EVBIT, EV_ABS); ioctl(fd, UI_SET_EVBIT, EV_SYN);
	ioctl(fd, UI_SET_KEYBIT, BTN_TOUCH);
	ioctl(fd, UI_SET_PROPBIT, INPUT_PROP_DIRECT);
	for (i = 0; i < 7 + press; i++) {
		struct uinput_abs_setup a;
		memset(&a, 0, sizeof(a)); a.code = ax[i][0]; a.absinfo.maximum = ax[i][1];
		ioctl(fd, UI_ABS_SETUP, &a);
	}
	memset(&s, 0, sizeof(s)); s.id.bustype = 0x18; s.id.vendor = ven; s.id.product = prod; s.id.version = ver;
	strlcpy(s.name, name, sizeof(s.name));
	ioctl(fd, UI_DEV_SETUP, &s); i = ioctl(fd, UI_DEV_CREATE);
	printf("made %s: %d\n", name, i);
	return fd;
}
static void ev(int fd, int t, int c, int v) { struct input_event e; memset(&e, 0, sizeof(e)); e.type = t; e.code = c; e.value = v; write(fd, &e, sizeof(e)); }
static int track = 1;
static void at(int fd, int x, int y, int first, int press)
{
	ev(fd, EV_ABS, ABS_MT_SLOT, 0);
	if (first) ev(fd, EV_ABS, ABS_MT_TRACKING_ID, track++);
	ev(fd, EV_ABS, ABS_MT_POSITION_X, x); ev(fd, EV_ABS, ABS_MT_POSITION_Y, y); ev(fd, EV_ABS, ABS_MT_TOUCH_MAJOR, first ? 13 : 14);
	if (press) ev(fd, EV_ABS, ABS_MT_PRESSURE, 0x4400);
	if (first) ev(fd, EV_KEY, BTN_TOUCH, 1);
	ev(fd, EV_ABS, ABS_X, x); ev(fd, EV_ABS, ABS_Y, y); ev(fd, EV_SYN, SYN_REPORT, 0);
}
static void up(int fd) { ev(fd, EV_ABS, ABS_MT_TRACKING_ID, -1); ev(fd, EV_KEY, BTN_TOUCH, 0); ev(fd, EV_SYN, SYN_REPORT, 0); }

int main(int argc, char **argv)
{
	int lng = argc > 1 && argv[1][0] == 'l', n, i;
	int g = mk("Goodix Capacitive TouchScreen", 0x0416, 0x2396, 0x2003, 0), h = mk("HiDeep Touchscreen", 0, 0, 0, 1);
	int c[4][2] = { {1000, 885}, {1000, 1035}, {200, 885}, {200, 1035} };

	if (lng && fork() == 0) {	// test only: step into the running Android and write down what it does with the touches
		int f; sleep(20); mkdir("/fp", 0755); mount("proc", "/fp", "proc", 0, 0);
		f = open("/fp/1/ns/mnt", O_RDONLY); if (f < 0 || setns(f, CLONE_NEWNS)) _exit(1);
		chdir("/"); execl("/system/bin/sh", "sh", "-c",
		 "export PATH=/system/bin; while [ \"$(getprop sys.boot_completed)\" != 1 ]; do sleep 2; done; while [ $(cut -d. -f1 /proc/uptime) -lt 66 ]; do sleep 1; done; O=/data/local/tmp/yf; mkdir -p $O; "
		 "for i in 1 2 3 4 5 6 7 8; do dumpsys input > $O/d$i 2>&1; done; screencap -p $O/s.png; sync; echo yftest-done > /dev/kmsg", (char *)0); _exit(1);
	}
	sleep(lng ? 60 : 6);
	for (n = 0; n < (lng ? 400 : 1); n++) {
		for (i = 0; i < 4; i++) {	// slow drag at each of the four places the mousepad could be
			int k;
			at(g, c[i][0], c[i][1], 1, 0); msleep(20);
			for (k = 1; k <= 25; k++) { at(g, c[i][0] - k, c[i][1] + 4 * k, 0, 0); msleep(12); }
			up(g); msleep(300);
		}
		at(h, 300, 480, 1, 1); msleep(80); at(h, 301, 480, 0, 1); msleep(20); up(h);
		if (lng) sleep(2);
	}
	if (lng) for (;;) sleep(1000);
	sleep(3);
	return 0;
}
