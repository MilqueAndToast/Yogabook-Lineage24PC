// SPDX-License-Identifier: GPL-2.0-only
/*
 * Sound and keyboard vibration for the Lenovo Yoga Book YB1-X90F/L.
 *
 * The Android firmware of this tablet does not describe its sound codec, its headset switch or its two vibration
 * drivers, so the drivers built into the kernel never find them. This module adds what the firmware leaves out and then
 * lets the Intel audio driver try again. It does nothing on any other computer.
 *
 * The wiring (addresses, pins, properties) comes from Yauhen Kharuzhy's YB1-X90 work:
 * https://github.com/jekhor/yogabook-linux-kernel
 */
#include <linux/acpi.h>
#include <linux/device.h>
#include <linux/dmi.h>
#include <linux/err.h>
#include <linux/gpio/consumer.h>
#include <linux/gpio/machine.h>
#include <linux/i2c.h>
#include <linux/irq.h>
#include <linux/module.h>
#include <linux/platform_device.h>
#include <linux/property.h>
#include <sound/soc-acpi.h>
#include <sound/soc-acpi-intel-match.h>

#define NAME	"yogabook-x90-audio"

static const struct dmi_system_id x90_ids[] = {
	{
		.matches = {
			DMI_EXACT_MATCH(DMI_SYS_VENDOR, "Intel Corporation"),
			DMI_EXACT_MATCH(DMI_PRODUCT_NAME, "CHERRYVIEW D1 PLATFORM"),
			DMI_EXACT_MATCH(DMI_PRODUCT_VERSION, "YETI-11"),
		},
	},
	{ }
};
MODULE_DEVICE_TABLE(dmi, x90_ids);

/* Pins. The clients below get these device names from their dev_name. */
static struct gpiod_lookup_table codec_pins = {
	.dev_id = "i2c-rt5677",
	.table = {
		GPIO_LOOKUP("INT33FF:03", 25, "realtek,reset", GPIO_ACTIVE_LOW),
		GPIO_LOOKUP("INT33FF:03", 18, "realtek,pow-ldo2", GPIO_ACTIVE_HIGH),
		GPIO_LOOKUP("INT33FF:03", 48, "speaker-enable", GPIO_ACTIVE_HIGH),
		GPIO_LOOKUP("rt5677", 2, "speaker-enable2", GPIO_ACTIVE_HIGH),
		GPIO_LOOKUP("rt5677", 4, "headphone-enable", GPIO_ACTIVE_HIGH),
		{ }
	},
};

static struct gpiod_lookup_table right_pins = {
	.dev_id = "i2c-drv2604l.0",
	.table = { GPIO_LOOKUP("INT33FF:00", 79, "enable", GPIO_ACTIVE_HIGH), { } },
};

static struct gpiod_lookup_table left_pins = {
	.dev_id = "i2c-drv2604l.1",
	.table = { GPIO_LOOKUP("INT33FF:01", 47, "enable", GPIO_ACTIVE_HIGH), { } },
};

static struct gpiod_lookup_table own_pins = {
	.dev_id = NAME,
	.table = { GPIO_LOOKUP("INT33FF:00", 77, "headset-irq", GPIO_ACTIVE_HIGH), { } },
};

static struct gpiod_lookup_table *pins[] = { &codec_pins, &right_pins, &left_pins, &own_pins };

static const struct property_entry codec_props[] = {
	PROPERTY_ENTRY_BOOL("realtek,lout1-differential"),
	PROPERTY_ENTRY_BOOL("realtek,lout2-differential"),
	PROPERTY_ENTRY_BOOL("realtek,lout3-differential"),
	PROPERTY_ENTRY_BOOL("realtek,in1-differential"),
	PROPERTY_ENTRY_BOOL("realtek,in2-differential"),
	{ }
};
static const struct software_node codec_node = { .properties = codec_props };

static const struct property_entry headset_props[] = {
	PROPERTY_ENTRY_U32("ti,micbias", 4),	/* 2.5 V */
	PROPERTY_ENTRY_U32("ti,debounce-insertion-ms", 2000),
	{ }
};
static const struct software_node headset_node = { .properties = headset_props };

static const struct property_entry vibrator_props[] = {
	PROPERTY_ENTRY_U32("vib-rated-mv", 1500),
	PROPERTY_ENTRY_U32("vib-overdrive-mv", 2100),
	PROPERTY_ENTRY_U32("mode", 0),		/* LRA */
	PROPERTY_ENTRY_U32("library-sel", 0),	/* none */
	{ }
};
static const struct software_node right_node = { .properties = vibrator_props };
static const struct software_node left_node = { .properties = vibrator_props };

static struct platform_device *own;

static struct i2c_client *add_client(const char *path, const char *type, u16 addr, const char *dev_name,
				     const struct software_node *node, int irq)
{
	struct i2c_board_info info = { .addr = addr, .dev_name = dev_name, .swnode = node, .irq = irq };
	struct i2c_adapter *adap;
	struct i2c_client *client;
	acpi_handle handle;

	if (ACPI_FAILURE(acpi_get_handle(NULL, (acpi_string)path, &handle))) {
		pr_warn(NAME ": bus %s not found\n", path);
		return NULL;
	}
	adap = i2c_acpi_find_adapter_by_handle(handle);
	if (!adap) {
		pr_warn(NAME ": bus %s has no driver\n", path);
		return NULL;
	}
	strscpy(info.type, type, sizeof(info.type));
	client = i2c_new_client_device(adap, &info);
	i2c_put_adapter(adap);
	if (IS_ERR(client)) {
		pr_warn(NAME ": could not add %s: %ld\n", dev_name, PTR_ERR(client));
		return NULL;
	}
	pr_info(NAME ": %s %s\n", dev_name, i2c_client_has_driver(client) ? "ready" : "did not start");
	return client;
}

static int headset_irq(void)
{
	struct gpio_desc *pin = gpiod_get(&own->dev, "headset-irq", GPIOD_IN);
	int irq;

	if (IS_ERR(pin)) {
		pr_warn(NAME ": headset pin: %ld\n", PTR_ERR(pin));
		return 0;
	}
	irq = gpiod_to_irq(pin);	/* the pin stays reserved */
	return irq > 0 ? irq : 0;
}

static struct snd_soc_acpi_mach x90_mach = {
	.id = "10EC5677",
	.drv_name = "cht-rt5677",
	.fw_filename = "intel/fw_sst_22a8.bin",
	.board = "cht_rt5677",
	.sof_tplg_filename = "sof-cht-rt5677.tplg",
};

static struct snd_soc_acpi_mach *x90_quirk(void *arg)
{
	return &x90_mach;
}

/* The kernel's table has an entry for tablets whose firmware lists no codec. Let that entry answer for this one. */
static bool use_x90_mach(void)
{
	struct snd_soc_acpi_mach *m;

	for (m = snd_soc_acpi_intel_cherrytrail_machines; m->id[0] || m->comp_ids; m++)
		if (!strcmp((const char *)m->id, "808622A8") && m->machine_quirk) {
			m->machine_quirk = x90_quirk;
			return true;
		}
	return false;
}

static int __init x90_audio_init(void)
{
	struct i2c_client *codec;
	struct device *lpe;
	int i, ret;

	if (!dmi_check_system(x90_ids))
		return -ENODEV;

	own = platform_device_register_simple(NAME, PLATFORM_DEVID_NONE, NULL, 0);
	if (IS_ERR(own))
		return PTR_ERR(own);
	for (i = 0; i < ARRAY_SIZE(pins); i++)
		gpiod_add_lookup_table(pins[i]);

	add_client("\\_SB_.PCI0.I2C1", "drv2604l", 0x5a, "drv2604l.0", &right_node, 0);
	add_client("\\_SB_.PCI0.I2C4", "drv2604l", 0x5a, "drv2604l.1", &left_node, 0);
	codec = add_client("\\_SB_.PCI0.I2C1", "rt5677", 0x2c, "rt5677", &codec_node, 0);
	add_client("\\_SB_.PCI0.I2C1", "ts3a227e", 0x3b, "ts3a227e", &headset_node, headset_irq());

	if (!codec || !i2c_client_has_driver(codec)) {
		pr_warn(NAME ": no codec, sound left as it was\n");
		return 0;
	}
	if (!use_x90_mach()) {
		pr_warn(NAME ": no free entry in the kernel's sound table\n");
		return 0;
	}
	lpe = bus_find_device_by_name(&platform_bus_type, NULL, "808622A8:00");
	if (!lpe) {
		pr_warn(NAME ": Intel audio device not found\n");
		return 0;
	}
	ret = device_attach(lpe);
	pr_info(NAME ": Intel audio driver %s (%d)\n", ret == 1 ? "started" : "did not start", ret);
	put_device(lpe);
	return 0;
}
module_init(x90_audio_init);
/* No exit: the kernel's sound table and the added devices refer to this module. */

MODULE_DESCRIPTION("Sound and keyboard vibration for the Lenovo Yoga Book YB1-X90");
MODULE_LICENSE("GPL");