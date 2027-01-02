/* Build with -I pointing to the patched vulkan_pc.c, as in build-vulkan-driver.sh.
 * Exercise its real render-node scan with a fake property and one accessible GPU.
 */
#include <assert.h>
#include <fcntl.h>
#include <stdio.h>
#include <string.h>
#include <unistd.h>

#define PROP_VALUE_MAX 92
#define I915_PARAM_CHIPSET_ID 4
#define DRM_IOCTL_I915_GETPARAM 1 /* sentinel, no real ioctl */
struct drm_i915_getparam { int param; int *value; };
typedef struct { const char *name; } drmVersion, *drmVersionPtr;

static drmVersion gpu;
static const char *property;
static int pci_id, ioctl_result, opens, closes, queries;
enum { render_fd = 42 };

static int fake_property_get(const char *key, char *value)
{
    assert(!strcmp(key, "persist.yogabook.vulkan.disable"));
    return snprintf(value, PROP_VALUE_MAX, "%s", property);
}

static int fake_open(const char *path, int flags)
{
    assert(flags == (O_RDWR | O_CLOEXEC));
    opens++;
    return !strcmp(path, "/dev/dri/renderD129") ? render_fd : -1;
}

static int fake_close(int fd)
{
    assert(fd == render_fd);
    closes++;
    return 0;
}

static drmVersionPtr drmGetVersion(int fd)
{
    assert(fd == render_fd);
    return &gpu;
}

static void drmFreeVersion(drmVersionPtr version)
{
    assert(version == &gpu);
}

static int drmIoctl(int fd, unsigned long request, void *arg)
{
    struct drm_i915_getparam *query = arg;
    assert(fd == render_fd && closes == 0);
    assert(request == DRM_IOCTL_I915_GETPARAM && query->param == I915_PARAM_CHIPSET_ID);
    queries++;
    *query->value = pci_id; /* An error must discard even a matching ID. */
    return ioctl_result;
}

#define VULKAN_DISPATCH_TEST
#define __system_property_get fake_property_get
#define open fake_open
#define close fake_close
#include "vulkan_pc.c"

static void check(const char *kernel, int id, int result, const char *expected)
{
    gpu.name = kernel;
    pci_id = id;
    ioctl_result = result;
    opens = closes = queries = 0;
    const char *lib = find_driver();
    assert(expected ? lib && !strcmp(lib, expected) : !lib);
    assert(opens == (expected ? 2 : 8) && closes == 1);
    assert(queries == (kernel && !strcmp(kernel, "i915")));
}

int main(void)
{
    property = "1";
    assert(!find_driver());
    assert(!opens && !queries && !closes);

    property = "";
    check("i915", 0x22b0, 0, "vulkan.intel_hasvk.so");
    property = "0";
    check("i915", 0x22b1, 0, "vulkan.intel_hasvk.so");
    property = "10";
    check("i915", 0x22b2, 0, "vulkan.intel.so");
    check("i915", 0x22af, 0, "vulkan.intel.so");
    check("i915", 0x22b0, -1, "vulkan.intel.so");
    check("xe", 0x22b0, 0, "vulkan.intel.so");
    check("amdgpu", 0x22b1, 0, "vulkan.radeon.so");
    check("virtio_gpu", 0x22b0, 0, "vulkan.virtio.so");
    check("nouveau", 0x22b0, 0, NULL);
    check(NULL, 0, 0, NULL);
    return 0;
}
