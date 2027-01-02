"""Generate X91 live ISO and portable UEFI menus from the same options."""
import argparse
from pathlib import Path
import re


def entries(model, install_id=None):
    if model not in ('X91F', 'X91L'):
        raise ValueError('unknown model')
    if install_id is not None and not re.fullmatch(model + '-[0-9a-f]{32}', install_id):
        raise ValueError('invalid portable installation ID')
    common = ('androidboot.hardware=pc androidboot.selinux=permissive '
              'firmware_class.path=/vendor/firmware console=tty0 printk.devkmsg=on '
              f'pc.src=lineage androidboot.yogabook.model={model} '
              'androidboot.lcd_density=220 fw_devlink=permissive')
    panel = 'video=DSI-1:1200x1920,rotate=90 fbcon=rotate:1'
    normal = f'loglevel=4 {panel} quiet'
    noroot = 'initcall_blacklist=kernelsu_init,kernelsu_init_early'
    label = 'Android 17' if install_id else 'Live USB'
    modes = [(label, normal, False),
             ('Debug', f'loglevel=7 {panel}', False),
             ('Safe graphics', 'loglevel=4 nomodeset', False)]
    if install_id:
        modes.append(('Recovery - temporary data', normal, True))
    if model == 'X91L':
        modes.append(('Modem data (charges possible)',
                      f'loglevel=4 {panel} androidboot.yogabook.modem=1', False))
    modes.append(('KernelSU enabled', normal, False))
    for title, extra, recovery in modes:
        live = int(not install_id or recovery)
        marker = install_id or f'{model}-live'
        args = f'{common} pc.live={live} androidboot.pc.live={live} pc.id={marker} {extra}'
        if title != 'KernelSU enabled':
            args += ' ' + noroot
        yield f'YB1-{model} - {title}', args


def write_menus(model, root, install_id=None):
    modes = list(entries(model, install_id))
    grub = 'set timeout=5\nset default=0\n'
    loop = grub
    refind = f"""timeout 5
enable_touch true
enable_mouse
big_icon_size 192
small_icon_size 64
showtools reboot,shutdown,firmware
scanfor manual
default_selection "{modes[0][0]}"
"""
    linux = ''
    # Portable boot files live on the same ESP as rEFInd. Do not search
    # other disks by volume label or offer the ISO-only GRUB fallback.
    volume = '' if install_id else '    volume "LINEAGE_PC"\n'
    for title, args in modes:
        linux += f'"{title}" "{args}"\n'
        refind += f'''
menuentry "{title}" {{
    icon /EFI/BOOT/icons/os_linux.png
{volume}    loader /lineage/kernel
    initrd /lineage/initrd.img
    options "{args}"
}}
'''
        entry = f'''
menuentry "{title}" {{
    linux /lineage/kernel {args}
    initrd /lineage/initrd.img
}}
'''
        grub += entry
        loop += entry.replace('\n    initrd', ' iso-scan/filename=${iso_path}\n    initrd')

    files = {'lineage/refind_linux.conf': linux}
    if not install_id:
        refind += """
menuentry "GRUB fallback" {
    icon /EFI/BOOT/icons/os_arch.png
    loader /EFI/BOOT/grubx64.efi
}
"""
        files['boot/grub/grub.cfg'] = grub
        files['boot/grub/loopback.cfg'] = loop
    files['EFI/BOOT/refind.conf'] = refind
    for name, data in files.items():
        path = root / name
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(data)
    if not install_id:
        (root / f'lineage/install-{model}-live.id').touch()


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    parser.add_argument('model', choices=('X91F', 'X91L'))
    parser.add_argument('root', type=Path)
    parser.add_argument('--install-id')
    args = parser.parse_args()
    write_menus(args.model, args.root, args.install_id)
