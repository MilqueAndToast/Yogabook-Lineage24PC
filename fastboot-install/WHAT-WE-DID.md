# What we did, and why

This is the story behind the kit: what went wrong when we put Android 17 on a Yoga Book YB1-X90F, how we found each cause, and what we changed. To install it, use the [guide](README.md). You do not need this file for that.

The original hardware tests were done on one tablet on December 29 and 30, 2026. Where we are not sure of a cause, this file says so.

## Contents

- [Where we started](#where-we-started)
- [Installing without a hub](#installing-without-a-hub)
- [The image that wrote "successfully" but was damaged](#the-image-that-wrote-successfully-but-was-damaged)
- [Getting the hardware to work](#getting-the-hardware-to-work)
- [Chrome and video](#chrome-and-video)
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

**Fastboot without buttons.** Once Android 17 runs, a restart into fastboot no longer needs the button combination. A small script ([fixes/fastboot](fixes/fastboot)) leaves a one-time note for the start menu, which then opens the tablet's own fastboot program. The note is cleared before it is used, so a failure cannot trap the tablet in fastboot.

## The image that wrote "successfully" but was damaged

This was the hardest part. The usual way to write a large image is `fastboot -S 200M flash userdata`, which sends it in parts. Every part reported success. Then the start-up stopped with "install folder not found on any disk".

We first blamed Lenovo's Android for resetting the partition. A storage check that we added to the start menu ruled that out: the partition was there, but its contents could not be read as a file system.

**The likely cause** is in the tablet's 2016 bootloader. Each part starts with a jump to the place where its data belongs. The old code calculates that jump in 32 bits, so a jump of more than 4 GB lands in the wrong place. Intel [fixed this](https://github.com/intel/kernelflinger/commit/77415a9f8d) in August 2016. We could not inspect the tablet's own copy of the code directly, but a simulation of the old behavior on a PC gave the same failure.

**The fix** is [tools/split_sparse.py](tools/split_sparse.py). It cuts the image into 36 pieces and replaces each long jump with several of at most 1 GB. It then plays the pieces back the way the old bootloader would, and compares the result with the original. The next installation started.

## Getting the hardware to work

### Touchscreen

This took four separate fixes, and each one hid the next.

1. **There was no driver.** This model has a HiDeep touchscreen. We built Linux's own `hideep` driver for the project's kernel, together with `lp855x_bl` for the backlight.
2. **The driver never started.** Linux makes a device wait until the parts it depends on are ready. In this kernel (7.4-rc3), the setup code for these tablets never marks one of those parts as ready, so the touch and keyboard drivers waited forever. The start option `fw_devlink=permissive` turns the rule off.
3. **The driver worked, but touch still did nothing useful.** The panel is mounted sideways. Android's log showed that it turned the Goodix touchscreen by 90 degrees but not the HiDeep one, because it had no settings file for it. [fixes/HiDeep_Touchscreen.idc](fixes/HiDeep_Touchscreen.idc) adds that file.
4. **Now and then, touch got stuck.** A tap opened a right-click menu, and then the screen ignored fingers for a while. We recorded what the touchscreen sends and found that it labels each new touch as a pen for the first few hundredths of a second, and only then as a finger. Android's log showed it rejecting touches 15 ms after they began, at the moment the label changes, and dropping the end of the touch as well. The app was left with a finger that never lifted. This screen has no pen sensor, so [a one-line driver patch](fixes/touch/hideep-always-finger.patch) now always reports a finger.

### Mousepad

The cursor appeared but did not move. There were two causes.

1. **It did not say that it was a touchpad.** The project's `halo-keyboard-handler` creates the mousepad as a virtual device but leaves out the property that marks it as one (`INPUT_PROP_POINTER`). [fixes/patch_halo.py](fixes/patch_halo.py) adds that one call to the finished program. It changes 39 bytes and leaves the size the same.
2. **Android thought every finger was a palm.** We found this by recording a real finger. The mousepad says it reports sizes from 0 to 255, but a real finger gave 255 to 1558, about 1230 on average. In tests with simulated fingers, the cursor moved normally up to size 150 and froze from size 230. The mousepad also reports no pressure, which Android waits for before it accepts a tap. [fixes/Halo_Keyboard_Touchpad.idc](fixes/Halo_Keyboard_Touchpad.idc) raises the palm limits and sets the pressure needed for a tap to zero.

The `Palm_Width` of 320 in that file is in millimeters, not in the mousepad's own units. The mousepad counts 8 units to a millimeter, so the new limit is about 2560 units, well above any finger we recorded. The drawback is that Android no longer rejects a resting palm by its size.

### Sound and key vibration

The build has the right audio drivers, but nothing used them. On the Windows models, the firmware tells Linux which sound chip is fitted and how it is wired. The X90F's Android firmware leaves that out, along with the headset switch and the two small motors under the keys.

[fixes/sound/yogabook-x90-audio.c](fixes/sound/yogabook-x90-audio.c) is a small driver that adds the missing descriptions and then lets the Intel audio driver try again. The wiring details come from Yauhen Kharuzhy's [Linux work on this model](https://github.com/jekhor/yogabook-linux-kernel). It has to load before anything else touches the same pins, so it is the first line of the build's own audio script. On our tablet, music plays through the speakers and the keys vibrate.

### Cameras

The camera app said that there was no camera. The tablet has two:

| Camera | Sensor | Live picture | Speed we measured |
|---|---|---|---|
| Rear | OV8858, 8 megapixels, autofocus | 1616x1208 | 24 frames a second |
| Front | OV2740, 2 megapixels, fixed focus | 1920x1080 | 30 frames a second |

There were six problems, one behind the other.

1. **The firmware describes both cameras wrongly.** Michal Bicz had already worked out what is wrong and how to correct it, in [yogabook-camera](https://github.com/mbicz/yogabook-camera). [fixes/camera/camtable.c](fixes/camera/camtable.c) does the same on the tablet itself. It copies the tablet's own firmware table, corrects the copy, and leaves it for the start menu to load. The firmware is never changed, and a table that does not look exactly as expected is left alone. The table contains memory addresses, so the copy is made again if those change.
2. **The drivers do not know this model.** The names, the clock, the data speed and the focus motor all differ from the Windows models. [fixes/camera/yb1-x90f-cameras.patch](fixes/camera/yb1-x90f-cameras.patch) adds them on top of the project's own camera patches.
3. **The camera library picked a size that gives no picture.** It took the first size on the rear camera's list, the full 8 megapixels. In that size our tablet delivers a single picture and then stops. [fixes/camera/shim.patch](fixes/camera/shim.patch) uses the largest size that gives a live picture, and scales it to whatever an app asks for, without stretching.
4. **Android refuses pictures that seem too large.** Its camera service checks each picture against a limit that depends on the size. The library now stays under it.
5. **The rear camera turns over with the keyboard.** It sits in the keyboard half. Fold that half behind the screen and the camera is upside down compared to the screen, and so were our photos. Android only knows one fixed angle for each camera. The tablet does notice the fold: a magnet switch tells Linux's Yoga Book driver, which then switches the keyboard off. The camera library looks for that before each picture and turns the picture by 180 degrees while the keyboard is folded back. The switch is only read when it changes, so if the tablet starts with the keyboard already folded, open it and fold it back once.
6. **Photos had only 2 megapixels.** The full size gives a single picture, but a photo needs only one. When an app asks for a photo in 3200x2400, the library stops the live picture, switches the camera to its full size, takes that one picture, and switches back. We tested the switch by itself first: it worked 6 times out of 6, with the picture about half a second after the start and the live picture back 0.3 seconds later. If a switch fails, the app gets the live picture instead, enlarged. About 1.5% of the picture is cut off at the edges, to get the exact 4:3 shape that apps look for.

A wrong table can stop Linux from starting, so there is a safety net: if a start with the corrected table does not get far enough, the start menu leaves the table out next time. Android then runs without cameras.

Video is choppy, about 4 to 5 frames a second, although the cameras deliver 24 and 30. We think the processor is too slow to compress video without help from the graphics chip, but we have not confirmed that.

### Vibration at every start

Once the vibration motors worked, the tablet buzzed for two seconds at every start. That was the driver calibrating them, one second each. Every motor is slightly different, and the chip needs to know how its motor responds to start and stop it cleanly. The chip forgets the result when the tablet is off, so the driver measures again each time. The original fix reused the measurements from one tablet on every unit.

The [loader](fixes/sound/yogabook-audio-load.sh) now asks the driver to calibrate when there is no complete saved pair. The driver checks that both chips finished successfully and reads back registers `0x18` through `0x1e`. The loader replaces `/data/vendor/yogabook/vibrator-cal` only after both readings succeed. Later starts restore the pair. A failed first measurement leaves the tablet ready to try again on the next start.

### Wired audio

The TS3A227E reports headphones and a headset microphone separately. The [jack watcher](fixes/sound/yogabook-jack.sh) uses these readings to switch the speaker amplifier and select the analog or digital microphone. The build reuses the ISO's actual speaker profile and available input routes. The release ISO includes HDMI and omits the memory-mapped ports in the checked-in audio policy.

### Thermal management and Wi-Fi-only startup

The kernel configuration enables drivers that the release leaves out of its module archive. The [thermal service](fixes/thermal) loads the missing drivers and their dependencies early. It leaves the kernel's thermal policy in place and does not open the watchdog. The legacy PCI driver can expose additional temperature sensors on Cherry Trail. The standalone DTS driver may find no matching device.

The X90F has no cellular modem. Both installation paths remove the radio and modem startup files, VINTF declaration, telephony feature file and product overlays as a group before Android starts. This also drops the forced xHCI power setting and the wait for a modem device. In the actual ISO, `pc-modemd` starts independently even without the radio service. The GNSS service normally connects to its socket. Check location behavior and logs on the X90F. The shared ISO and other models are unchanged.

### The profile picker at every start

The build shows a login screen at every start, even when the tablet has only one profile. Android has a hidden setting that skips it (`persist.user.hsum_boot_strategy`), and we tried that first. It worked, but the home screen app crashed three times during that start: it loaded before the profile's storage was open. A small script ([fixes/owner](fixes/owner)) now starts the profile in the background, waits until its storage is open, and then switches to it. The picker still shows for a few seconds. The script does nothing if there are several profiles, or if the profile has a screen lock.

### Folding the keyboard back

While checking the camera fix, we found a start after which the tablet did not notice the fold at all. Linux's Yoga Book driver waits until both the keyboard and the pen chip have answered. That time the pen chip had not answered, and Linux does not ask a second time. A small script ([fixes/fold](fixes/fold)) now asks again after the start. In every start since then, the pen chip answered the first time, so we have not yet seen the script having to ask.

### USB debugging

The PC did not see the tablet at all, because the build had no driver for the tablet's USB device port. We built `dwc3` and `dwc3-pci`, and [fixes/yogabook-usb.sh](fixes/yogabook-usb.sh) sets up the connection when Android starts.

It then worked through a dock but stalled when plugged straight into the PC: replies arrived only when the PC sent something else. **We think** the cause is USB link power saving. [A small driver patch](fixes/dwc3-pci-cherrytrail-lpm.patch) turns that off. It is included, but we have not yet confirmed that it cures the stall.

### Building drivers for someone else's kernel

A driver loads only if it matches the kernel. [tools/kernelinfo.py](tools/kernelinfo.py) reads the settings and function fingerprints out of the project's finished kernel. [startup/build-modules.sh](startup/build-modules.sh) builds our drivers from the same Linux version and stops if any fingerprint differs.

### Speed

Opening a panel takes about 60 ms a frame, where 16 ms would look smooth. The processor and the graphics chip both run at full speed while it happens. On our tablet we tried turning off window blur and compiling the main apps in advance. Neither made a measurable difference. Shorter animations may feel quicker, but they do not change the speed. None of this is in the kit.

## Chrome and video

### Vulkan on Cherry Trail

The original dispatcher sent every i915 device to the same Intel driver. The [patched dispatcher](fixes/graphics/vulkan_pc_cht.patch) asks each i915 render node for its PCI device ID. It selects the bundled HasVK driver for `0x22b0` and `0x22b1` and keeps the original mapping otherwise. The 32-bit and 64-bit dispatchers both honor `persist.yogabook.vulkan.disable=1`. Testing on the tablet is still needed to determine whether this changes Chrome or WebGL behavior.

### Chrome crashes

Chrome 159 crashed again and again on our tablet: its graphics process could not create picture buffers and kept restarting. We tried eight settings, for 15 seconds each. Only `--disable-features=AndroidSurfaceControl` stopped it. Web pages and YouTube then opened without restarts in those tests, but WebGL pages (3D graphics) still failed. In a later video test with the setting on, five graphics errors were logged again.

The setting is **not in the kit**. Chrome reads it from the file `/data/local/tmp/chrome-command-line` only while Chrome is chosen as the debug app, and then shows a warning about stability and security. We have not tested whether it lasts over a restart.

### Video decoding in the graphics chip

The original project includes a service that gives video work to the graphics chip, but its Intel driver does not support this older chip (Cherry Trail). The processor did everything. [startup/build-video-driver.sh](startup/build-video-driver.sh) builds Intel's older i965 driver, which does. [A small patch](fixes/video/one-layer-import.patch) makes it accept a picture that arrives as one layer with two planes.

Android now lists hardware decoders for H.264 and VP8, and a hardware encoder for H.264. YouTube normally chose a format the chip cannot decode, so for the test we made the page ask for H.264:

| YouTube 720p60 in Chrome | Chrome's page process | Dropped frames |
|---|---|---|
| Before, normal format | about 231% of one core | 311 of 567 |
| With the driver, H.264 | about 111% of one core | 156 of 303 |

Each is one short run. The processor has much less to do, but the picture is **not smoother yet**, and we do not know why. The kit does not change which format YouTube picks.

The driver reports that it can decode H.265, but Android does not list it. We have not found out why.

After we wrote the image with this driver, the first restart ended in a black screen until we held the power button. The startup log shows the driver being installed only at the next start, so it is probably not the cause, but we do not know what was. One more restart worked normally.

## How the fixes get into Android

The backlight driver and a first copy of the touchscreen driver are built into the Android image. The Android image also gets the Wi-Fi-only cleanup. The start partition carries that cleanup and the other fixes in `yogafix.img` so an update can apply them to an existing installation.

Before every start, [startup/yogafix](startup/yogafix) compares its files with the ones in the Android image and copies over any that are missing or different. It also prepares the camera table. Then it starts Android. If a step fails, Android still starts.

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

The table records the original tests. The [X90F checks](README.md#checking-the-x90f) for the new changes still need a tablet.

| Where | What |
|---|---|
| On the tablet | Backup, BIOS entry, writing, both kinds of start entry, DnX recovery, startup, picture, backlight, keyboard keys, touchscreen, speakers, key vibration, both cameras (live picture, photos, video), full-size and turned photos with the keyboard folded back, opening the only profile by itself, H.264 decoding in the graphics chip, Wi-Fi connection, USB debugging through a dock, restarting into fastboot by command |
| On the tablet, with simulated fingers | Mousepad cursor and tap to click, at the sizes that a real finger gave |
| In a virtual machine | The backup program with a stand-in tablet, driver loading, startup, the version without root, the camera safety net |
| On a PC | The camera library with every picture size and keyboard position, and with failures while taking a photo, the old bootloader's behavior with large images, and a clean build compared with the images on the working tablet |
| Against a simulated tablet only | The combined Windows script, `yogabook.ps1`. The real installation used separate scripts that did the same steps |

## Still open

- The mousepad with a real finger, now that the palm fix is in place
- USB debugging with the tablet plugged straight into a PC
- Smoother video recording
- Headphones, sleep, pen and charging
- A full return to Lenovo's Android
- `yogabook.ps1` and the version without root on a real tablet
- Chrome: a lasting fix for the crashes, and WebGL
- Video playback: dropped frames, H.265, and getting YouTube to choose H.264 by itself
- The black screen after one update
