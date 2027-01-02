# LineageOS 24 on the Windows Yoga Books

Use **X91F** for the Wi-Fi YB1-X91F and **X91L** for the LTE YB1-X91L. Both have experimental Android 17 builds. Start with the live ISO. Neither has been tested on a physical tablet with these changes.

| Image | Normal boot | Recovery |
| --- | --- | --- |
| Live ISO | User data and metadata in RAM | Restart for a fresh session |
| Portable IMG | Apps, settings and metadata on the USB drive | **Recovery - temporary data** starts with RAM data on the same system image |

The builder writes regular files only. Both images omit the eMMC installer and Android erase service. Neither installs Android on internal storage. The [X90F Android kit](../fastboot-install/README.md) has a different boot and recovery process. Never flash its partitions, use its Windows installer or apply its ACPI overrides on an X91.

## How this compares with the X90F

| Area | X91F and X91L full builds | Still to verify |
| --- | --- | --- |
| Storage | Persistent USB, RAM recovery and offline backups | First boot, persistence, restoration and return to Windows on each model. Internal dual boot is outside this installer. |
| Display and input | Native touch and backlight support, Halo pointer and tap fixes, bounded pen probe retry and single-user startup | Panel brightness, touch accuracy, pen, hinge and resume |
| Sound and vibration | Native codec and two ACPI motors, plus wired audio and microphone routing | Actual channel selection, key vibration and cold-start calibration behavior. There is no X90F calibration cache. |
| Camera and video | Android camera size and capture fixes, rear image rotation using the X91 keyboard and pen, i965 video and HasVK selection | Real capture sizes, frame rates, hardware decoding and GPU stability |
| Power and diagnostics | Intel and ACPI thermal drivers and watchdog registration, local checks | Temperatures, sustained load, suspend, charging and battery life. Thermal policy and watchdog ownership stay unchanged. |
| Connectivity | Wi-Fi and Bluetooth on both, opt-in modem data on X91L | Wireless reliability, SIM and GNSS. USB stays in host mode for storage, so cable debugging is unavailable through that port. |

## Build on Linux

Use a Linux filesystem, root for loop mounts and SELinux labels, and new output directories. Budget 45 GiB free for both full builds with an existing kit, plus separate space to build the kit or save backups. Dependencies include Bash, Python 3, GNU coreutils, findutils, diffutils, grep, sed, awk, util-linux (including sfdisk and losetup), e2fsprogs, dosfstools, cpio, gzip, mtools, xorriso, attr, kmod, GCC, libc development headers, patch and binutils.

1. Obtain the four ISO parts, part checksums and full ISO checksum from [iso-build-32](https://github.com/balajigb1967/Yogabook-Lineage24PC/releases/tag/iso-build-32). Follow the [reassembly instructions](../README.md#automated-github-iso-build). The builder checks the original SHA-256 before mounting the ISO read-only.
2. For the full build use your own verified local [kit build](../fastboot-install/README.md#1-build-the-images-linux). From the repository root, `sudo bash fastboot-install/build.sh /root/yogabook` also obtains the ISO. Stop there. No Lenovo files, tablet, debugging key or firmware steps are needed. Never use an untrusted kit. The manifest detects corruption but cannot authenticate its source.
3. Run the command for your exact model. Adjust the paths if you downloaded the ISO separately.

```bash
iso=/root/yogabook/lineage-pc-24.0-yogabook-gapps.iso
kit=/root/yogabook/kit
sudo bash x91-live/build.sh X91F "$iso" "$HOME/x91f" "$kit" --portable
sudo bash x91-live/build.sh X91L "$iso" "$HOME/x91l" "$kit" --portable
```

The full build checks the kit checksum and compares its kernel byte for byte with the ISO. It copies only i965 video, the two Vulkan dispatchers and the thermal and watchdog modules. It rebuilds the camera library against the ISO. The X91 keeps its native panel, Wacom pen, audio, DRV2604 vibration and camera drivers.

Omit `--portable` for just the enhanced live ISO. Omit both the kit argument and `--portable` for a basic live ISO with stock graphics, media and thermal support. Run `sha256sum -c *.sha256` in the output directory before imaging. Each portable build uses a fresh installation ID to match its boot files to its own Android partition.

## First boot

- Confirm the full model on the tablet label. Back up Windows, have its recovery media and recovery key available and leave firmware security settings unchanged. Keep real accounts and sensitive data off these experimental images. SELinux is permissive, saved data is not protected by this builder, and Android can see internal storage.
- Start without a SIM or other storage. Use a spare USB drive that can be erased. Check its model and capacity, then use a raw image writer to write the matching **live ISO** to that USB drive. Never select the internal disk. Use the one-time firmware boot menu, select the USB drive and choose **Live USB**. If the firmware refuses the image or the model check stops boot, power off and remove the drive.
- After a successful live test, shut down. Write the **portable IMG** to a separate spare USB drive of at least 16 GB with 512-byte logical sectors. It contains a 128 MiB EFI partition with x64 rEFInd and an ext4 Android partition in a fixed 12 GiB disk image. Leave extra capacity unused. Decline any request from Windows to format or repair it.
- Choose **Android 17**, create a disposable file and reboot. Check that it remains. Try **Recovery - temporary data**, confirm the file is absent, then return to **Android 17** and check the file again. Recovery uses the same system and may save boot logs. It cannot fix a damaged system or filesystem.
- To return to Windows, shut down completely and unplug the drive. Confirm Windows and its files are intact. Do not unplug a running installation or connect an original and its clone together.

## Boot choices and diagnostics

The normal, debug, safe graphics, recovery and modem entries request that the kernel skip both KernelSU initialization calls. Only **KernelSU enabled** leaves them enabled. Verify the actual root state on hardware. **Safe graphics** uses `nomodeset`. The portable image uses the same EFI partition for the loader, kernel and initrd. The live ISO also has a GRUB fallback.

Automatic network ADB and preapproved debugging keys are removed. USB is needed for the running system, so the X90 USB gadget service is omitted. From a local Android shell, run `sh /vendor/bin/yogabook-check` for a read-only report. Unknown can mean restricted access. File presence alone cannot confirm a working driver. Never post raw logs, serial numbers or subscriber identifiers.

With one unlocked user the owner service can skip the profile picker. Set `persist.yogabook.picker` to `1` to keep the picker. The enhanced build selects HasVK for supported Cherry Trail GPUs. To compare with Vulkan disabled, set `persist.yogabook.vulkan.disable` to `1` from an authorized shell and restart. Set it back to `0` and restart to undo the comparison. Persistent settings need the portable image.

## Mobile data on X91L

X91F removes telephony declarations, overlays, startup services and the modem wait. X91L retains its SIM, XMM7260 radio, APNs and the shared MBIM channel. Android mobile data defaults off on first boot. The radio can still register. Remove the SIM to prevent cellular use.

**Modem data (charges possible)** opts into the separate PC data daemon after the SIM is loaded and the radio service is running. Use it only with permission and a suitable plan. The Android mobile data switch may not stop this daemon. Power off and remove the SIM after testing. Registration, data, DNS, shutoff, client contention and GNSS need separate tests. This build omits the old carrier-specific route command.

## Back up and restore a portable installation

Shut down Android, disconnect the drive and attach it to a Linux PC. Unmount all its partitions. Use `lsblk -o NAME,TRAN,SIZE,MODEL,MOUNTPOINTS` to verify the whole USB source. Specify a new private directory on another disk. The example uses a placeholder. Substitute the exact USB device and model, or use a saved 12 GiB IMG as the input.

```bash
sudo python3 -I x91-live/backup.py X91F /dev/disk/by-id/usb-YOUR_DRIVE "$HOME/x91f-backup"
sudo sh -c 'cd "$1" && sha256sum -c SHA256SUMS' sh "$HOME/x91f-backup"
```

The tool opens the source read-only, checks the layout, model and boot marker, copies the fixed image and re-reads it for comparison. A failed copy may leave an incomplete directory. Keep the original and use only a verified backup. A checksum confirms the copy, not the health of the original filesystem. The backup contains private data. Store it securely.

For recovery, verify the checksum again. Write the saved IMG to a different empty USB drive of equal or greater capacity. Boot the copy alone and verify your data before touching the original. For updates, keep the working installation and its backup, build to a new directory and test on separate media. Writing a fresh image erases existing data on the selected drive.

## Verification

The builder reopens the live image, checks the EFI boot area, runs the release BusyBox guard and checks each menu entry with the release `pc-init --plan`. It verifies the portable GPT, FAT and ext4 filesystems, compares the saved system image and checks the separate persistent and recovery plans.

From the repository root, run these host checks. The camera simulation also needs libyuv.

```bash
python3 -B x91-live/test.py
python3 -B x91-live/test-backup.py
sh x91-live/test-services.sh
sh fastboot-install/test/test-jack.sh
sh fastboot-install/test/test-wifi-only.sh
python3 -I fastboot-install/test/test-android-files.py
bash fastboot-install/test/run-camera-test.sh
```

Test each model separately. Record the image checksum and boot choice. Compare basic and enhanced live boots on the same hardware and peripherals before testing saved data.

1. Check touch at all corners, pen mode, rotation, brightness, Halo keys, pointer, tap, vibration on both sides, keyboard lighting, Wi-Fi, Bluetooth, charging and sleep/resume. Confirm the keyboard turns off when folded and returns on unfolding.
2. Check both cameras, focus, photos, rear orientation when folded, video with sound, H.264 playback, Vulkan selection and thermal readings under the same workload. The X90F calibration cache and firmware table edits do not apply to the X91.
3. Start audio quietly. Check speakers, headphones and a four-pole headset during playback and recording. Verify speaker mute, microphone selection and both routes after unplugging. Repeat after a cold boot.
4. Verify the radio behavior above, root choices, profile picker, saved files, backup recovery and Windows startup. Record failures separately from untested features.

The [kit license notes](../fastboot-install/README.md#license) cover reused components. The source ISO and its components retain their own redistribution terms.
