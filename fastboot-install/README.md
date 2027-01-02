# Android 17 on the Yoga Book YB1-X90F, over one USB cable

This kit installs the Android 17 build from [balajigb1967/Yogabook-Lineage24PC](https://github.com/balajigb1967/Yogabook-Lineage24PC) (`iso-build-32`) on a Lenovo Yoga Book **YB1-X90F** (the Wi-Fi Android model, 64 GB). It needs a Windows PC and a USB cable: no hub, keyboard or USB stick. It also gets the touchscreen, the mousepad, both cameras, the speakers, key vibration and USB debugging working.

> **Read this first**
> - Tested on **one** YB1-X90F. Unlocking and installing each erase the tablet's apps, accounts and files. A mistake can leave it unable to start.
> - Do the backup in step 4. Some partitions (`factory`, `config`, `persistent`) are unique to your tablet and cannot be downloaded.
> - The original build is rooted (KernelSU). This kit can also install it [without root](#with-or-without-root). In both versions SELinux only logs problems instead of blocking them, so do not keep sensitive accounts on it.
> - Never flash this kit to an X90L, X91F or X91L. The separate [X91 builder](../x91-live/README.md) can read selected driver files from a locally built kit. The Windows models have different firmware and storage layouts.

## What works

These tablet results describe the previous kit. The new per-tablet calibration, wired audio, thermal drivers, Vulkan selection and Wi-Fi-only startup still need a physical X90F test. See [Checking the X90F](#checking-the-x90f).

| Item | State |
|---|---|
| Startup, picture, backlight, Halo keyboard keys, touchscreen | Works |
| Speakers, key vibration | Works |
| Both cameras: live picture and photos | Works from the second start on. Photos are up to 3200x2400 (rear, with autofocus) and 1920x1080 (front). The rear picture turns the right way up when you fold the keyboard behind the screen |
| Video recording | Works with sound, but the picture is choppy: about 4 to 5 frames a second |
| Playing video | The graphics chip now decodes H.264, seen working in Chrome. YouTube at 720p60 still drops about half the frames. VP8 is offered but not tested. VP9, AV1 and H.265 are not offered, so the processor does that work |
| Chrome | Crashes repeatedly with its normal settings (seen with version 159), and 3D web pages (WebGL) do not work. See [Chrome and video](WHAT-WE-DID.md#chrome-and-video) |
| Mousepad cursor and tap to click | Works in tests with simulated finger data on the tablet |
| Wi-Fi | Connects |
| USB debugging over the cable | Works through a USB hub or dock, with occasional short drops. A direct connection stalled; the fix for that is included but not confirmed |
| Speed | Slow. Opening a panel takes about 60 ms a frame |
| Headphones, microphone quality, sleep, pen, charging | Not tested |

The installation was first done step by step with separate scripts. This kit combines them. The original drivers were compared with the ones on the working tablet. The combined Windows script has only been run against a simulated tablet.

## With or without root

Choose one of two root settings when you install. The build also makes a radio rollback image for each setting.

| Version | Command | KernelSU |
|---|---|---|
| Rooted (as in the original project) | `.\yogabook.ps1 Install` | Starts with the kernel. Its app is not included |
| Without root | `.\yogabook.ps1 Install -NoRoot` | Never starts |

The version without root adds `initcall_blacklist=kernelsu_init,kernelsu_init_early` to the kernel's startup options, so the kernel skips KernelSU. In a virtual machine, the same kernel gave KernelSU's root control to a program without this option and refused it with the option. It has **not been run on a tablet yet**.

It does not turn this into a locked-down tablet: the bootloader stays unlocked, Secure Boot stays off and SELinux stays permissive.

You can switch later without losing data: `.\yogabook.ps1 Update -NoRoot` or `.\yogabook.ps1 Update`.

## What you need

- The tablet, well charged, and a USB data cable.
- A Windows 10 or 11 PC with about 65 GB free, [Android platform-tools](https://developer.android.com/tools/releases/platform-tools) on PATH, and [Google's USB driver](https://developer.android.com/studio/run/win-usb).
- Linux for building. [WSL](https://learn.microsoft.com/windows/wsl/install) on the same PC is fine. Tested with Fedora 45:

  ```
  sudo dnf install git curl gcc glibc-static gawk make flex bison bc patch cpio file busybox python3 kmod attr e2fsprogs dosfstools mtools android-tools grub2-tools grub2-tools-extra grub2-efi-x64-modules openssl-devel elfutils-libelf-devel dwarves meson ninja-build unzip pkgconf-pkg-config
  ```
- Lenovo's firmware package for the YB1-X90F, for its `boot.img` (see [below](#lenovos-firmware-package)).

## Lenovo's firmware package

Only one file from it is used: `boot.img`, which holds Lenovo's own kernel for the backup program. It is not in this repository because it belongs to Lenovo.

| Detail | Value |
|---|---|
| Where | [YB1-X90F folder on lolinet](https://mirrors-obs-2.lolinet.com/firmware/lenowow/2016/Yoga_Book/YB1-X90F/), an unofficial mirror |
| File | [`YB1-X90F_USR_S000408_1704201342_WW06_BP_ROW-flashfiles.zip`](https://mirrors-obs-2.lolinet.com/firmware/lenowow/2016/Yoga_Book/YB1-X90F/YB1-X90F_USR_S000408_1704201342_WW06_BP_ROW-flashfiles.zip) |
| Size | 2,659,886,816 bytes (2.7 GB) |
| SHA-256 of the zip | `9d908d77986093eb64b213f21af93d00130d65f2d04d17718b811cb99c3d179d` |
| SHA-256 of `boot.img` | `599a1b2135cf33f9b757c22019bcbc2759643796e5eeb1348567774259dbb604` |

The checksums are from the copy used here, not from Lenovo. They show that you have the same file, not that Lenovo published it. In PowerShell, `Get-FileHash boot.img` shows yours.

Open the zip and copy only `boot.img` out. **Do not run or flash anything else from the package.** This version was used on a tablet running Android 6.0.1; other versions were not tested.

**From Lenovo itself:** in December 2026, Lenovo's [download page for the Yoga Book](https://pcsupport.lenovo.com/us/en/products/tablets/yoga-series/yoga-book/downloads/driver-list) had no firmware for this model, only the [kernel source code](https://pcsupport.lenovo.com/us/en/downloads/ds118515-open-source-code-lenovo-yb1-x90fl). Lenovo's PC program [Software Fix](https://support.lenovo.com/us/en/downloads/ds101291-rescue-and-smart-assistant-lmsa) (formerly Rescue and Smart Assistant) may still be able to fetch it. Lenovo support [suggested it for this model in 2021](https://forums.lenovo.com/t5/Yoga-Book-Android/Lenovo-Yoga-Book-YB1-X90F-brick-and-won-t-start-after-update/m-p/5097395), but we did not try it. Its rescue function erases the tablet.

## Three ways into fastboot

- **From Lenovo's Android:** `adb reboot bootloader`
- **From Android 17:** `.\yogabook.ps1 Fastboot`, without any buttons. It needs USB debugging, and it works after step 8
- **DnX mode, the dependable way:** with the tablet off, hold both volume buttons and Power. `yogabook.ps1` recognizes this mode and starts the tablet's own fastboot from it. It needs the files from step 5. Use `-Serial NORMAL -DnxSerial DNX` with the action, substituting the two values you observed for that tablet with `fastboot devices`. Only the `YETI…` and `YETI-…` forms with identical suffixes are paired. If they differ, stop and use normal fastboot.

If Windows does not recognize the tablet in either mode, run `tools\usb-driver.ps1` as administrator while it is connected.

## Installing

Steps marked **Linux** run in this folder in WSL. Steps marked **PC** run in PowerShell on Windows, in the folder that holds `yogabook.ps1`. The examples use `C:\yogabook`, which WSL sees as `/mnt/c/yogabook`. If PowerShell refuses to run the script, first run `Set-ExecutionPolicy -Scope Process RemoteSigned`.

### 1. Build the images (Linux)

```
sudo ./build.sh /root/yogabook /mnt/c/Users/YOU/.android/adbkey.pub
```

This downloads about 7 GB, checks it, builds the kernel modules, camera library, video driver and both Vulkan dispatchers, and prepares the images. If it stops, run it again; finished steps are skipped. The second argument is optional: it approves your PC for USB debugging in advance, which helps if touch does not work. The file exists once you have used `adb` on that PC.

The build finishes by checking the ISO, the installed system against the one used for userdata, the ordered piece list, all four FAT filesystems, the root and radio options on every Android menu entry, the kernel, drivers and startup payload. To repeat this on the unprepared Linux build, run `sudo bash test/verify-build.sh /root/yogabook`. Stop on any error. Rebuild the affected step and its dependents. Leave the original Linux kit unpersonalized and prepare only a copy.

Then build the backup program from the `boot.img` in [Lenovo's package](#lenovos-firmware-package), here placed in `C:\yogabook`, and copy the kit to Windows:

```
sudo ./backup/build-backup.sh /mnt/c/yogabook/boot.img /root/yogabook/kit
sudo cp -r /root/yogabook/kit /mnt/c/yogabook/
cp yogabook.ps1 /mnt/c/yogabook/
```

### 2. Unlock the bootloader (tablet and PC)

**This erases the tablet's apps, accounts and files.** In Settings, About tablet, tap Build number seven times. In Developer options, turn on **OEM unlocking** and **USB debugging**. Then:

```
adb reboot bootloader
fastboot flashing unlock
```

Confirm on the tablet. Let Android start, and set it up without accounts.

### 3. Get ready for the backup (tablet)

Turn on USB debugging again and approve the PC. The backup needs 8 GB free on the tablet.

### 4. Back up the tablet (PC)

Connect only the intended X90F. Keep a separate kit and backup folder for each unit. Use `-Kit` and `-Backup` to select nondefault paths. The backup folder must be new. If needed, select the exact normal fastboot ID with `-Serial`. The script requires that same ID in stock Android over adb. Check the model and both IDs before continuing. If they differ or two devices report the same ID, stop.

```
adb reboot bootloader
.\yogabook.ps1 Backup
```

The tablet runs a small program from memory. It sets every partition except the data one to read-only, copies them, and restarts. The script then copies the backup to the PC and checks it. The tablet checksums its firmware archive as well as the partitions. Windows verifies the transfer in a temporary folder, records a hash of the serial and marks the backup complete only after the checks pass. If copying fails, leave the finished tablet copy intact and repeat step 4 with the same tablet. **Keep a second copy somewhere else.** Do not share it: it holds serial numbers and other data unique to your tablet.

### 5. Make the files for your tablet (Linux)

```
sudo ./backup/prepare.sh /mnt/c/yogabook/yogabook-backup /mnt/c/yogabook/kit
```

This checks the backup again, confirms that your partitions match this kit, writes your own `loader.efi` and startup entries to `kit\tablet`, and adds `loader.efi` to all four start partition images so that Android can restart into fastboot. If it reports different partitions, stop: the kit does not fit your tablet. **Do not share the images after this step.** They now contain Lenovo's file.

The installer checks the serial and the prepared kit together. Install also rechecks the backup. These checks catch mix-ups and damage. They cannot prove the provenance of files from other people or distinguish duplicate serials.

**Existing backups** made before serial binding have no `device.sha256` or original checksum for `efivars.tar`. Only if you independently know which tablet produced the backup and trust the archive, start with a fresh kit copy, append `--legacy` to the step 5 command and enter that tablet's original normal fastboot serial when prompted. This binds the prepared kit without changing the old backup. Never guess or use this option to override a mismatch.

### 6. Turn off Secure Boot (PC and tablet)

```
adb reboot bootloader
.\yogabook.ps1 Bios
```

The tablet opens its BIOS. Turn off Secure Boot, save and exit. From now on the tablet shows "bootloader error code 04" for some seconds at startup. That only means Secure Boot is off.

### 7. Install (PC)

Put the tablet in fastboot, then run one of these:

```
.\yogabook.ps1 Install            # rooted
.\yogabook.ps1 Install -NoRoot    # without root
```

It verifies the backup and kit, asks you to type `ERASE`, writes the images and starts Android 17 **once**. Do not unplug the tablet while it writes. If a piece fails, leave the tablet in fastboot. Check the cable and kit, then run the same command from the beginning. Do not make the new boot entry the default until Android has started successfully.

### 8. Make it the default (PC)

Until this step, the next restart goes back to Lenovo's startup. When Android 17 has started well, turn the tablet off, enter DnX mode and run the following command with both IDs from the same unit. In normal fastboot, omit the two serial options.

```
.\yogabook.ps1 MakeDefault -Serial NORMAL -DnxSerial DNX
```

The cameras work from this second start on. The first start only prepares a corrected copy of a firmware table for them. The firmware itself is not changed.

## Checking the X90F

After Android finishes starting, run the [read-only checks](test/check-hardware.sh) from this folder with one authorized X90F connected. In a Linux shell or Windows Command Prompt, run `adb shell sh < test/check-hardware.sh`. In PowerShell, run `cmd /c "adb shell sh < test/check-hardware.sh"`.

- Compare the first start with the next cold start on the same tablet. Expect a short buzz for calibration, then quiet starts. A denied read of the private calibration file is inconclusive.
- At low volume, test the speakers, headphones and a headset with a microphone. Repeat the checks after each change and after unplugging. Verify audio with playback and a voice recording.
- Check thermal zones and readings, Wi-Fi, Bluetooth, USB and location behavior. Expect no active XMM7260 or pc-modemd service, no telephony overlays and no modem wait. Some optional sensors may be absent.
- Try Chrome and a WebGL page with the default Vulkan driver. If graphics regress, use `adb shell setprop persist.yogabook.vulkan.disable 1`, then restart. Set the property to `0` and restart to restore the default. Seeing the driver files alone cannot confirm which driver an app loaded.

## If something goes wrong

| What you see | What to do |
|---|---|
| "bootloader error code 04" | Normal with Secure Boot off. Wait |
| The profile picker shows for a few seconds at the start | Normal. With a single profile, the tablet then opens it by itself. To choose yourself every time, run `adb shell setprop persist.yogabook.picker 1` |
| The key vibration feels weak or uneven | Each tablet measures both motors once and saves the result. To force a new measurement at every start, change `calibrate=0` to `calibrate=1` in [fixes/patch_android_files.py](fixes/patch_android_files.py) and follow [Changing a fix later](#changing-a-fix-later) |
| "unknown command 'fetch'" or "avb footer" | Harmless messages from newer fastboot versions |
| The tablet restarts again and again | Hold Power until it is off, then use DnX mode and `Install` or `Update` |
| "install folder not found on any disk" | The large image was not written correctly. Run `Install` again |
| Android starts but touch does not work | Choose "Android 17 (with startup messages)" in the start menu and look for lines with `yogafix` |
| No cameras after installing or updating | Restart once more. If they are still missing, `adb shell "logcat -d -b kernel"` shows lines with `yogafix: cameras` that say why |
| Android stops starting after the cameras were added | Restart again: the start menu leaves the camera table out after a failed start. You can also choose "Android 17 without cameras" |
| The camera picture freezes for a few seconds when you switch cameras | Wait. It recovered by itself after about 3 seconds |
| Rear pictures are upside down after starting the tablet with the keyboard already folded back | Open the keyboard and fold it back once. The switch is only read when it changes |
| adb stalls or shows "offline" | Connect through a USB hub or dock |

**Going back to Lenovo's Android** has not been tested from start to finish. The kit never writes Lenovo's `system`, `boot`, `recovery` or first bootloader partition. In fastboot, run `fastboot flash oemvars kit\tablet\boot-order-original.txt`, then `fastboot flash bootloader2` with `p2-android_bootloader2.img` from your backup, then `fastboot format userdata`.

Do not install system updates from inside Android 17. An update replaces the prepared system image.

## Changing a fix later

For the first build after these changes, use a fresh work folder or clear the `done-modules`, `done-boot`, `done-system` and `done-userdata` markers. Keep the video build cache for the Vulkan build. An X90F update removes the LTE service declarations and overlays from the Android image. Flashing an older start partition alone will not restore those files.

Edit the files in [fixes](fixes) or [startup](startup), delete `done-boot` in the work folder (and `done-modules` if you changed a driver), and run `build.sh` again. For the video driver, delete `done-video` as well. Copy the fresh kit into a separate PC folder and repeat step 5 there with the original backup. Keep the whole prepared folder together, including the new `tablet` directory and checksums. Use the matching `yogabook.ps1`. Run `.\yogabook.ps1 Update` with `-Kit` pointing at that folder. Include `-NoRoot` if you use that version. After an update, restart the tablet once more to get the cameras back.

### Undo the Wi-Fi-only cleanup

Use `.\yogabook.ps1 Update -RestoreRadio` to restore the original iso-build-32 modem declarations, telephony overlays and startup script, including on an installation cleaned by the earlier kit. Add `-NoRoot` to keep KernelSU disabled. A normal `Update` with the same root choice reapplies the Wi-Fi-only cleanup. Both actions flash only the start partition. Early boot then changes the system files without formatting userdata. Do not run `Install` for this.

This rollback can bring back the modem wait and forced USB power setting. It adds no cellular hardware. Compare USB and location behavior on the same X90F before and after the change. Check the `yogafix` boot log for failures. A completed flash alone does not verify the first Android boot.

### Offline regression checks

On Linux, run `python3 -I test/test-backup.py`, `python3 -I test/test-sparse.py` and `sh test/test-wifi-only.sh`. In PowerShell, run `.\test\test-installer.ps1`. These use temporary fixtures and simulated USB commands. They do not establish that a physical tablet can boot or recover.

## What the fixes do

For how each problem was found, see [What we did, and why](WHAT-WE-DID.md).

| Problem | Cause | Fix |
|---|---|---|
| Touch and Halo keyboard drivers never start | Kernel 7.4-rc3 holds them back, waiting for a part that is never marked ready | `fw_devlink=permissive` in [startup/grub.cfg](startup/grub.cfg) |
| No touchscreen or backlight driver | The build does not include the ones this model needs | `hideep` and `lp855x_bl`, added by [system/build-system.sh](system/build-system.sh) |
| Taps open a right-click menu, then touch stops reacting | The touchscreen labels each new touch as a pen for a moment. Android then loses track of it and never sees it end | [fixes/touch](fixes/touch), one line in the `hideep` driver |
| Touch still does nothing | The touchscreen has no settings file, so Android does not rotate it | [fixes/HiDeep_Touchscreen.idc](fixes/HiDeep_Touchscreen.idc) |
| The cursor appears but does not move | 1. `halo-keyboard-handler` does not declare its mousepad as a touchpad. 2. A real finger reports a size of about 1200 on a scale of 0 to 255, so Android takes it for a palm | 1. [fixes/patch_halo.py](fixes/patch_halo.py) 2. [fixes/Halo_Keyboard_Touchpad.idc](fixes/Halo_Keyboard_Touchpad.idc) |
| The PC does not see the tablet | No driver for the tablet's USB device port | `dwc3` and `dwc3-pci`, plus [fixes/yogabook-usb.sh](fixes/yogabook-usb.sh) |
| No cameras | The firmware describes both cameras wrongly, and the drivers do not know this model | [fixes/camera](fixes/camera): `camtable.c` corrects a copy of the firmware's table, and a patch extends the drivers |
| The camera app opens but shows no picture, or refuses sizes | The project's camera library asks for the full 8-megapixel size, which gives no live picture on this tablet | [fixes/camera/shim.patch](fixes/camera/shim.patch) picks a size that works and scales it to what the app asks for |
| Rear photos have only 2 megapixels | In its full size, the camera gives one picture and then stops, so the live picture cannot use it | [fixes/camera/shim.patch](fixes/camera/shim.patch) switches to the full size for each photo and back |
| Rear camera pictures are upside down with the keyboard folded behind the screen | That camera is in the keyboard half, so folding turns it over. Android only knows one fixed angle for each camera | [fixes/camera/shim.patch](fixes/camera/shim.patch) turns the picture while the keyboard is folded back |
| After some starts, the keyboard stays on when you fold it back | The driver that notices the fold waits for the pen chip, which sometimes misses its only chance to answer | [fixes/fold](fixes/fold) asks it again |
| No sound, no key vibration | The firmware leaves out the sound chip and the two vibration drivers | [fixes/sound/yogabook-x90-audio.c](fixes/sound/yogabook-x90-audio.c) adds them |
| The tablet vibrates for two seconds at every start | The vibration driver calibrates both motors each time, because the chips forget the result without power | [fixes/sound/yogabook-x90-audio.c](fixes/sound/yogabook-x90-audio.c) restores the values saved by this tablet after its first successful measurement |
| The profile picker appears at every start, even with one profile | The build always starts with its login screen | [fixes/owner](fixes/owner) opens the profile if there is only one |
| Fastboot needs a button combination | Android 17 has no way to ask for it | [fixes/fastboot](fixes/fastboot) and an entry in the start menu |
| adb stalls without a hub | Probably USB link power saving | [fixes/dwc3-pci-cherrytrail-lpm.patch](fixes/dwc3-pci-cherrytrail-lpm.patch) |
| Android does not start after `fastboot -S` | Probably a position error past 4 GB in this 2016 bootloader, which Intel [fixed later](https://github.com/intel/kernelflinger/commit/77415a9f8d) | [tools/split_sparse.py](tools/split_sparse.py) makes pieces with no jump over 1 GB |

`build-system.sh` also makes USB debugging ask for approval, closes its network port (5555), and removes a helper that erases the internal storage.

**How it starts:** `bootloader2` holds GRUB, the kernel and two startup images. The second one, `yogafix.img`, runs [startup/yogafix](startup/yogafix) first. That copies the fixed files into `system.img` if they are missing or different, then starts Android. If a step fails, Android still starts.

[test](test) has a stand-in touch device for testing in a virtual machine, a script that records a real finger over adb, and `run-camera-test.sh`, which checks the camera library on a PC with every picture size.

## Not included

Lenovo's files (`boot.img`, `loader.efi`), the Android image and the kernel source are not in this folder. The scripts take them from your own tablet, from Lenovo's package or from the original downloads.

## License

The kit uses the [MIT license](LICENSE) with the file-specific exceptions and upstream terms below. Linux changes use [GPL-2.0-only](LICENSE-GPL-2.0.txt) unless otherwise indicated.

| File | Based on |
|---|---|
| [fixes/dwc3-pci-cherrytrail-lpm.patch](fixes/dwc3-pci-cherrytrail-lpm.patch), [fixes/touch](fixes/touch) | Linux |
| [fixes/camera/yb1-x90f-cameras.patch](fixes/camera/yb1-x90f-cameras.patch) | Linux and the original project's camera patches |
| [fixes/camera/camtable.c](fixes/camera/camtable.c) (GPL-2.0 or later) | [mbicz/yogabook-camera](https://github.com/mbicz/yogabook-camera), Copyright (C) 2026 Michal Bicz |
| [fixes/video/one-layer-import.patch](fixes/video/one-layer-import.patch) | [Intel's i965 video driver](https://github.com/intel/intel-vaapi-driver) (MIT) |
| [fixes/sound/yogabook-x90-audio.c](fixes/sound/yogabook-x90-audio.c) | Wiring details from [jekhor/yogabook-linux-kernel](https://github.com/jekhor/yogabook-linux-kernel) |

[fixes/camera/shim.patch](fixes/camera/shim.patch) changes a file of the original project, which has no license. Our changes in it are MIT; the file itself is not ours.

The [Vulkan patch](fixes/graphics/vulkan_pc_cht.patch) modifies the [device tree dispatcher](../upstream_device_tree/vulkan) under [Apache-2.0](../upstream_device_tree/LICENSE). Preserve the license and notices and identify modifications when redistributing it.

These terms cover only this folder. The rest of the repository comes from [the original project](https://github.com/balajigb1967/Yogabook-Lineage24PC), which had no license when this folder was added. The images you build also contain other people's software, such as Android, Linux and Google's apps, which keeps its own terms.
