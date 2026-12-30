# Android 17 on the Yoga Book YB1-X90F, over one USB cable

This kit installs the Android 17 build from [balajigb1967/Yogabook-Lineage24PC](https://github.com/balajigb1967/Yogabook-Lineage24PC) (`iso-build-32`) on a Lenovo Yoga Book **YB1-X90F** (the Wi-Fi Android model, 64 GB). It needs a Windows PC and a USB cable: no hub, keyboard or USB stick. It also fixes the touchscreen, the mousepad and USB debugging.

> **Read this first**
> - Tested on **one** YB1-X90F. Unlocking and installing each erase the tablet's apps, accounts and files. A mistake can leave it unable to start.
> - Do the backup in step 4. Some partitions (`factory`, `config`, `persistent`) are unique to your tablet and cannot be downloaded.
> - The original build is rooted (KernelSU). This kit can also install it [without root](#with-or-without-root). In both versions SELinux only logs problems instead of blocking them, so do not keep sensitive accounts on it.
> - Not for the X90L (mobile data), X91F or X91L (Windows). They were not tested.

## What works

| Item | State |
|---|---|
| Startup, picture, backlight, Halo keyboard keys, touchscreen | Works |
| Mousepad cursor and tap to click | Works in tests with simulated finger data on the tablet |
| Wi-Fi | Connects |
| USB debugging over the cable | Works through a USB hub or dock, with occasional short drops. A direct connection stalled; the fix for that is included but not confirmed |
| Speed | Slow. Opening a panel takes about 60 ms a frame |
| Sound, sleep, pen, charging | Not tested |

The installation was first done step by step with separate scripts. This kit combines them. Its images were compared with the ones on the working tablet, but the combined Windows script has only been run against a simulated tablet.

## With or without root

The build makes two start partitions from the same files. Choose one when you install; everything else is the same.

| Version | Command | KernelSU |
|---|---|---|
| Rooted (as in the original project) | `.\yogabook.ps1 Install` | Starts with the kernel. Its app is not included |
| Without root | `.\yogabook.ps1 Install -NoRoot` | Never starts |

The version without root adds `initcall_blacklist=kernelsu_init,kernelsu_init_early` to the kernel's startup options, so the kernel skips KernelSU. In a virtual machine, the same kernel gave KernelSU's root control to a program without this option and refused it with the option. It has **not been run on a tablet yet**.

It does not turn this into a locked-down tablet: the bootloader stays unlocked, Secure Boot stays off and SELinux stays permissive.

You can switch later without losing data: `.\yogabook.ps1 Update -NoRoot` or `.\yogabook.ps1 Update`.

## What you need

- The tablet, well charged, and a USB data cable.
- A Windows 10 or 11 PC with about 60 GB free, [Android platform-tools](https://developer.android.com/tools/releases/platform-tools) on PATH, and [Google's USB driver](https://developer.android.com/studio/run/win-usb).
- Linux for building. [WSL](https://learn.microsoft.com/windows/wsl/install) on the same PC is fine. Tested with Fedora 45:

  ```
  sudo dnf install git curl gcc make flex bison bc patch cpio file busybox python3 kmod attr e2fsprogs dosfstools mtools android-tools grub2-tools-extra grub2-efi-x64-modules openssl-devel elfutils-libelf-devel dwarves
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

## Two ways into fastboot

- **From Lenovo's Android:** `adb reboot bootloader`
- **DnX mode, the dependable way:** with the tablet off, hold both volume buttons and Power. `yogabook.ps1` recognizes this mode and starts the tablet's own fastboot from it. It needs the files from step 5.

If Windows does not recognize the tablet in either mode, run `tools\usb-driver.ps1` as administrator while it is connected.

## Installing

Steps marked **Linux** run in this folder in WSL. Steps marked **PC** run in PowerShell on Windows, in the folder that holds `yogabook.ps1`. The examples use `C:\yogabook`, which WSL sees as `/mnt/c/yogabook`. If PowerShell refuses to run the script, first run `Set-ExecutionPolicy -Scope Process RemoteSigned`.

### 1. Build the images (Linux)

```
sudo ./build.sh /root/yogabook /mnt/c/Users/YOU/.android/adbkey.pub
```

This downloads 6 GB, checks it, builds four drivers and prepares the images. If it stops, run it again; finished steps are skipped. The second argument is optional: it approves your PC for USB debugging in advance, which helps if touch does not work. The file exists once you have used `adb` on that PC.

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

```
adb reboot bootloader
.\yogabook.ps1 Backup
```

The tablet runs a small program from memory. It sets every partition except the data one to read-only, copies them, and restarts. The script then copies the backup to the PC and checks it. **Keep a second copy somewhere else.** Do not share it: it holds serial numbers and other data unique to your tablet.

### 5. Make the files for your tablet (Linux)

```
sudo ./backup/prepare.sh /mnt/c/yogabook/yogabook-backup /mnt/c/yogabook/kit
```

This checks the backup again, confirms that your partitions match this kit, and writes your own `loader.efi` and startup entries to `kit\tablet`. If it reports different partitions, stop: the kit does not fit your tablet.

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

It checks every file, asks you to type `ERASE`, writes the images and starts Android 17 **once**. Do not unplug the tablet while it writes. If a piece fails, run the same command again.

### 8. Make it the default (PC)

Until this step, the next restart goes back to Lenovo's startup. When Android 17 has started well, turn the tablet off, enter DnX mode and run:

```
.\yogabook.ps1 MakeDefault
```

## If something goes wrong

| What you see | What to do |
|---|---|
| "bootloader error code 04" | Normal with Secure Boot off. Wait |
| "unknown command 'fetch'" or "avb footer" | Harmless messages from newer fastboot versions |
| The tablet restarts again and again | Hold Power until it is off, then use DnX mode and `Install` or `Update` |
| "install folder not found on any disk" | The large image was not written correctly. Run `Install` again |
| Android starts but touch does not work | Choose "Android 17 (with startup messages)" in the start menu and look for lines with `yogafix` |
| The status bar stops reacting to taps and swipes | Turn the screen off and on. Android missed the end of a touch (seen once, cause unknown) |
| adb stalls or shows "offline" | Connect through a USB hub or dock |

**Going back to Lenovo's Android** has not been tested from start to finish. The kit never writes Lenovo's `system`, `boot`, `recovery` or first bootloader partition. In fastboot, run `fastboot flash oemvars kit\tablet\boot-order-original.txt`, then `fastboot flash bootloader2` with `p2-android_bootloader2.img` from your backup, then `fastboot format userdata`.

Do not install system updates from inside Android 17. An update replaces the prepared system image.

## Changing a fix later

Edit the files in [fixes](fixes) or [startup](startup), delete `done-boot` in the work folder (and `done-modules` if you changed the driver patch), and run `build.sh` again. Copy the new `bootloader2` images and `SHA256SUMS.txt` to the kit on the PC and run `.\yogabook.ps1 Update`, with `-NoRoot` if you use that version. Your data stays.

## What the fixes do

For how each problem was found, see [What we did, and why](WHAT-WE-DID.md).

| Problem | Cause | Fix |
|---|---|---|
| Touch and Halo keyboard drivers never start | Kernel 7.4-rc3 holds them back, waiting for a part that is never marked ready | `fw_devlink=permissive` in [startup/grub.cfg](startup/grub.cfg) |
| No touchscreen or backlight driver | The build does not include the ones this model needs | `hideep` and `lp855x_bl`, added by [system/build-system.sh](system/build-system.sh) |
| Touch still does nothing | The touchscreen has no settings file, so Android does not rotate it | [fixes/HiDeep_Touchscreen.idc](fixes/HiDeep_Touchscreen.idc) |
| The cursor appears but does not move | 1. `halo-keyboard-handler` does not declare its mousepad as a touchpad. 2. A real finger reports a size of about 1200 on a scale of 0 to 255, so Android takes it for a palm | 1. [fixes/patch_halo.py](fixes/patch_halo.py) 2. [fixes/Halo_Keyboard_Touchpad.idc](fixes/Halo_Keyboard_Touchpad.idc) |
| The PC does not see the tablet | No driver for the tablet's USB device port | `dwc3` and `dwc3-pci`, plus [fixes/yogabook-usb.sh](fixes/yogabook-usb.sh) |
| adb stalls without a hub | Probably USB link power saving | [fixes/dwc3-pci-cherrytrail-lpm.patch](fixes/dwc3-pci-cherrytrail-lpm.patch) |
| Android does not start after `fastboot -S` | Probably a position error past 4 GB in this 2016 bootloader, which Intel [fixed later](https://github.com/intel/kernelflinger/commit/77415a9f8d) | [tools/split_sparse.py](tools/split_sparse.py) makes pieces with no jump over 1 GB |

`build-system.sh` also makes USB debugging ask for approval, closes its network port (5555), and removes a helper that erases the internal storage.

**How it starts:** `bootloader2` holds GRUB, the kernel and two startup images. The second one, `yogafix.img`, runs [startup/yogafix](startup/yogafix) first. That copies the fixed files into `system.img` if they are missing or different, then starts Android. If a step fails, Android still starts.

[test](test) has a stand-in touch device for testing in a virtual machine, and a script that records a real finger over adb.

## Not included

Lenovo's files (`boot.img`, `loader.efi`), the Android image and the kernel source are not in this folder. The scripts take them from your own tablet, from Lenovo's package or from the original downloads.

## License

The files in this folder are under the [MIT license](LICENSE), with one exception: [fixes/dwc3-pci-cherrytrail-lpm.patch](fixes/dwc3-pci-cherrytrail-lpm.patch) changes Linux kernel code, so it is under [GPL-2.0](LICENSE-GPL-2.0.txt).

This covers only this folder. The rest of the repository comes from [the original project](https://github.com/balajigb1967/Yogabook-Lineage24PC), which had no license when this folder was added. The images you build also contain other people's software, such as Android, Linux and Google's apps, which keeps its own terms.
