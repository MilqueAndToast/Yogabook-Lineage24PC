# What we did, and why

This is the story behind the kit: what went wrong when we put Android 17 on a Yoga Book YB1-X90F, how we found each cause, and what we changed. To install it, use the [guide](README.md). You do not need this file for that.

The work was done on one tablet on December 29 and 30, 2026. Where we are not sure of a cause, this file says so.

## Contents

- [Where we started](#where-we-started)
- [Installing without a hub](#installing-without-a-hub)
- [The image that wrote "successfully" but was damaged](#the-image-that-wrote-successfully-but-was-damaged)
- [Getting the hardware to work](#getting-the-hardware-to-work)
- [How the fixes get into Android](#how-the-fixes-get-into-android)
- [Safety changes](#safety-changes)
- [The version without root](#the-version-without-root)
- [How it was tested](#how-it-was-tested)
- [Still open](#still-open)

## Where we started

The [original project](https://github.com/balajigb1967/Yogabook-Lineage24PC) had already done the big job: Android 17 for the Yoga Book, with its own kernel and support for the Halo keyboard. We used its release `iso-build-32`. Two things did not suit our tablet:

- **Its installer starts from a USB stick and erases all internal storage.** We had one USB cable, no hub, and wanted to keep Lenovo's startup files as a way back.
- **Our YB1-X90F has a different touchscreen (HiDeep) from the one the build has a driver for (Goodix).** The project lists the X90F as supported, but we found no report of this build running on one.

We kept the project's kernel exactly as released. It contains code that is not in the public kernel source, so we could not have rebuilt the same one. Everything we needed was added beside it, as separate drivers and settings files.

## Installing without a hub

Lenovo's fastboot can write partitions over the cable. That is enough for the whole installation, once four problems are solved.

**Where to put it.** The tablet has an unused 100 MB partition, `bootloader2`. Ours was empty. It now holds the start menu (GRUB), the kernel and the startup images. Android itself goes in the large data partition. Lenovo's `system`, `boot`, `recovery` and first bootloader partition are never written.

**Backing up first.** Lenovo's Android does not let you copy its partitions without root. `fastboot boot` can start a system from memory without installing it, so we combined Lenovo's own kernel with a small backup program ([backup/bk-init](backup/bk-init)). It checks that the partitions are the expected ones, sets all of them except the data partition to read-only, copies them into the tablet's normal storage, and restarts. On our tablet that took about four minutes.

**Reaching the BIOS and adding a start entry.** Both normally need a keyboard. Lenovo's fastboot also accepts firmware settings through `fastboot flash oemvars`, and we used that for three things:

| Setting | Effect |
|---|---|
| `OsIndications` | The next restart opens the BIOS, where Secure Boot can be turned off |
| `BootNext` | Android 17 starts once. The normal order stays as it was |
| `BootOrder` | Android 17 becomes the default |

The start entry contains an ID that belongs to one tablet's partition, so [tools/boot_entry.py](tools/boot_entry.py) makes it from your own backup. Do not copy these files between tablets.

**Getting back to fastboot.** After the data partition is replaced, Lenovo's Android can no longer start, and an unfinished installation can leave the tablet restarting again and again. Ours did. Holding both volume buttons and Power with the tablet off opens a lower-level mode (DnX), and from there the tablet's own `loader.efi` brings fastboot back in about 10 seconds. The button combination can take a few tries, but it is the way back that we came to rely on.

## The image that wrote "successfully" but was damaged

This was the hardest part. The usual way to write a large image is `fastboot -S 200M flash userdata`, which sends it in parts. Every part reported success. Then the start-up stopped with "install folder not found on any disk".

We first blamed Lenovo's Android for resetting the partition. A storage check that we added to the start menu ruled that out: the partition was there, but its contents could not be read as a file system.

**The likely cause** is in the tablet's 2016 bootloader. Each part starts with a jump to the place where its data belongs. The old code calculates that jump in 32 bits, so a jump of more than 4 GB lands in the wrong place. Intel [fixed this](https://github.com/intel/kernelflinger/commit/77415a9f8d) in August 2016. We could not inspect the tablet's own copy of the code directly, but a simulation of the old behavior on a PC gave the same failure.

**The fix** is [tools/split_sparse.py](tools/split_sparse.py). It cuts the image into 36 pieces and replaces each long jump with several of at most 1 GB. It then plays the pieces back the way the old bootloader would, and compares the result with the original. The next installation started.

## Getting the hardware to work

### Touchscreen

This took three separate fixes, and each one hid the next.

1. **There was no driver.** This model has a HiDeep touchscreen. We built Linux's own `hideep` driver for the project's kernel, together with `lp855x_bl` for the backlight.
2. **The driver never started.** Linux makes a device wait until the parts it depends on are ready. In this kernel (7.4-rc3), the setup code for these tablets never marks one of those parts as ready, so the touch and keyboard drivers waited forever. The start option `fw_devlink=permissive` turns the rule off.
3. **The driver worked, but touch still did nothing useful.** The panel is mounted sideways. Android's log showed that it turned the Goodix touchscreen by 90 degrees but not the HiDeep one, because it had no settings file for it. [fixes/HiDeep_Touchscreen.idc](fixes/HiDeep_Touchscreen.idc) adds that file.

### Mousepad

The cursor appeared but did not move. There were two causes.

1. **It did not say that it was a touchpad.** The project's `halo-keyboard-handler` creates the mousepad as a virtual device but leaves out the property that marks it as one (`INPUT_PROP_POINTER`). [fixes/patch_halo.py](fixes/patch_halo.py) adds that one call to the finished program. It changes 39 bytes and leaves the size the same.
2. **Android thought every finger was a palm.** We found this by recording a real finger. The mousepad says it reports sizes from 0 to 255, but a real finger gave 255 to 1558, about 1230 on average. In tests with simulated fingers, the cursor moved normally up to size 150 and froze from size 230. The mousepad also reports no pressure, which Android waits for before it accepts a tap. [fixes/Halo_Keyboard_Touchpad.idc](fixes/Halo_Keyboard_Touchpad.idc) raises the palm limits and sets the pressure needed for a tap to zero.

The `Palm_Width` of 320 in that file is in millimeters, not in the mousepad's own units. The mousepad counts 8 units to a millimeter, so the new limit is about 2560 units, well above any finger we recorded. The drawback is that Android no longer rejects a resting palm by its size.

### USB debugging

The PC did not see the tablet at all, because the build had no driver for the tablet's USB device port. We built `dwc3` and `dwc3-pci`, and [fixes/yogabook-usb.sh](fixes/yogabook-usb.sh) sets up the connection when Android starts.

It then worked through a dock but stalled when plugged straight into the PC: replies arrived only when the PC sent something else. **We think** the cause is USB link power saving. [A small driver patch](fixes/dwc3-pci-cherrytrail-lpm.patch) turns that off. It is included, but we have not yet confirmed that it cures the stall.

### Building drivers for someone else's kernel

A driver loads only if it matches the kernel. [tools/kernelinfo.py](tools/kernelinfo.py) reads the settings and function fingerprints out of the project's finished kernel. [startup/build-modules.sh](startup/build-modules.sh) builds the four drivers from the same Linux version and stops if any fingerprint differs.

### Speed

Opening a panel takes about 60 ms a frame, where 16 ms would look smooth. The processor and the graphics chip both run at full speed while it happens. On our tablet we tried turning off window blur and compiling the main apps in advance. Neither made a measurable difference. Shorter animations may feel quicker, but they do not change the speed. None of this is in the kit.

## How the fixes get into Android

The touchscreen and backlight drivers are built into the Android image. The other fixes are kept in the small start partition instead, in `yogafix.img`.

Before every start, [startup/yogafix](startup/yogafix) compares its files with the ones in the Android image and copies over any that are missing or different. Then it starts Android. If a step fails, Android still starts.

We did it this way for speed. Rewriting the Android partition takes about nine minutes and erases your data. Rewriting the start partition takes about 20 seconds and keeps it. That made it practical to try one fix after another.

## Safety changes

| Change | Reason |
|---|---|
| USB debugging asks for approval | The build accepted any computer without asking |
| The network port for debugging (5555) is closed | Anyone on the same network could have tried to connect |
| The "erase internal storage" helper is removed | It could wipe the whole tablet |

These do not make it a locked-down tablet. The bootloader is unlocked, Secure Boot is off, and SELinux only logs problems. Do not keep sensitive accounts on it.

## The version without root

The project's kernel has KernelSU built in, and we could not rebuild the kernel without it. Linux can be told to skip a built-in part at startup, so the version without root adds `initcall_blacklist=kernelsu_init,kernelsu_init_early` to the start options.

In a virtual machine, a test program got root control from the same kernel without this option and was refused with it. Android also started to its first setup screen. This version has not been run on a tablet.

## How it was tested

| Where | What |
|---|---|
| On the tablet | Backup, BIOS entry, writing, both kinds of start entry, DnX recovery, startup, picture, backlight, keyboard keys, touchscreen, Wi-Fi connection, USB debugging through a dock |
| On the tablet, with simulated fingers | Mousepad cursor and tap to click, at the sizes that a real finger gave |
| In a virtual machine | The backup program with a stand-in tablet, driver loading, startup, the version without root |
| On a PC | The old bootloader's behavior with large images, and a clean build compared with the images on the working tablet |
| Against a simulated tablet only | The combined Windows script, `yogabook.ps1`. The real installation used separate scripts that did the same steps |

## Still open

- The mousepad with a real finger, now that the palm fix is in place
- USB debugging with the tablet plugged straight into a PC
- Sound, sleep, pen and charging. The X90F may need an extra sound driver
- A full return to Lenovo's Android
- `yogabook.ps1` and the version without root on a real tablet
- The status bar stopped reacting to touch once. Turning the screen off and on fixed it, and we do not know the cause
