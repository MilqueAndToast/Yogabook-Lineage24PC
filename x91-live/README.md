# Try LineageOS 24 on the Windows Yoga Books

These experimental images boot from USB. Android keeps user data and metadata in RAM. Restarting discards the session. Neither model has been tested on a physical tablet with these changes.

| Tablet | USB image | Radio behavior |
| --- | --- | --- |
| YB1-X91F | `X91F` | Wi-Fi only. Omits both modem services, the LTE startup wait, telephony features, overlays and associated properties. |
| YB1-X91L | `X91L` | Retains the XMM7260 radio, SIM support and APNs. Android mobile data defaults off. A separate menu entry opts into the PC modem daemon. |
| YB1-X90F | [Separate Android kit](../fastboot-install/README.md) | Do not use the X91 images or mix the installers. |

Both X91 profiles use the release kernel's existing hardware descriptions. They add Halo pointer and tap handling, wired headphones and headset microphone routing. They omit the X90F firmware overrides, partition assumptions and calibration module. The normal shared ISO builder is unchanged.

## Build on Linux

Use a Linux filesystem with at least 25 GiB free for two builds and the source ISO. Keep the output outside the repository. You need root for loop mounts and SELinux labels, Bash, Python 3, GNU coreutils, findutils, grep, sed, awk, util-linux, e2fsprogs, cpio, gzip, mtools and xorriso.

1. Download the four ISO parts, `SHA256SUMS.parts` and the ISO checksum from [iso-build-32](https://github.com/balajigb1967/Yogabook-Lineage24PC/releases/tag/iso-build-32). Follow the [reassembly instructions](../README.md#automated-github-iso-build) in a clean directory. The builder also checks the complete image against a pinned SHA-256 before mounting it.
2. From the repository root, use the command matching the tablet. Each build requires a **new** output directory. The source ISO stays read-only.

```bash
iso="$HOME/Downloads/lineage-pc-24.0-yogabook-gapps.iso"
sudo bash x91-live/build.sh X91F "$iso" "$HOME/x91f-live"
sudo bash x91-live/build.sh X91L "$iso" "$HOME/x91l-live"
```

The output directory contains an ISO and its checksum. Run `sha256sum -c *.iso.sha256` there before using the image. The builder checks the filesystem and reopens the output to verify the boot menus, EFI image, installation marker, temporary data plan and Android configuration. For small host tests, run `python3 -B x91-live/test.py`, `sh fastboot-install/test/test-jack.sh` and `python3 fastboot-install/test/test-android-files.py`.

## First boot and recovery

- Confirm the full model from the tablet label. Back up Windows and have its recovery media and any disk recovery key available. Leave firmware security settings unchanged. Use a spare USB drive whose contents can be erased. Verify the destination before writing an image. Never target the tablet's internal disk.
- Start without a SIM or other storage attached. Use the firmware's one-time boot menu and select the USB drive, then **Live USB**. If the firmware rejects it, stop. The early check accepts only the matching `Lenovo YB1-X91F` or `Lenovo YB1-X91L` product name and the matching live boot options. If it stops, power down and check the label and image.
- The live menus omit installation and persistent data. The eMMC installer and Android erase service are removed. The system can still see internal storage and the bootloader can save logs on writable source media. Avoid mounting or modifying Windows partitions. Keep personal accounts off this test build. It inherits permissive SELinux and the release kernel. Automatic network ADB and preapproved debugging keys are removed.
- Power off, unplug the USB drive and start Windows normally. Confirm Windows and your files are intact before further experiments.

## What to check on each model

Record the model, ISO checksum and boot entry. Use the same tablet and peripherals for comparisons. Do not share serial numbers, subscriber identifiers, raw logs or keys.

1. Check touch in all corners, panel rotation, Wi-Fi, Bluetooth, both cameras, keyboard, pointer, tap, vibration, sleep and wake. Compare a cold boot with a second boot.
2. Start sound at low volume. Check speakers, headphones and a four-pole headset. Unplug and reconnect during playback and recording. Verify the speakers mute on insertion, the correct microphone records and both original routes return on removal.
3. On X91F check for absent cellular settings. On X91L verify Wi-Fi works without a SIM first. The **Live with modem data** option can incur charges. Use it only with permission and a suitable data plan. It waits for a loaded SIM and running radio service before starting `pc-modemd`. The radio itself can register even in the default session. Remove the SIM if you need to prevent cellular use. Verify registration, data, DNS, mobile data shutoff and GNSS separately. The two clients still share a modem, so reliable data service and GNSS remain unverified.

The [kit license notes](../fastboot-install/README.md#license) describe the reused fixes. The source ISO and its components retain their own redistribution terms.
