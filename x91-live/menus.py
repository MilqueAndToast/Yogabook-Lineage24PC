"""Generate the live menus for all boot paths from one set of options."""
import argparse
from pathlib import Path


def write_menus(model, root):
    if model not in ('X91F', 'X91L'):
        raise ValueError('unknown model')
    common = ('androidboot.hardware=pc androidboot.selinux=permissive '
              'firmware_class.path=/vendor/firmware console=tty0 printk.devkmsg=on '
              f'pc.src=lineage pc.live=1 androidboot.pc.live=1 pc.id={model}-live '
              'androidboot.lcd_density=220')
    panel = 'video=DSI-1:1200x1920,rotate=90 fbcon=rotate:1'
    grub = 'set timeout=5\nset default=0\n'
    loop = grub
    refind = """timeout 5
enable_touch true
enable_mouse
big_icon_size 192
small_icon_size 64
showtools reboot,shutdown,firmware
scanfor manual
default_selection "Live USB"
"""
    linux = ''
    modes = [('Live USB', f'loglevel=4 {panel} quiet'),
             ('Live debug', f'loglevel=7 {panel}'),
             ('Live safe graphics', 'loglevel=4 nomodeset')]
    if model == 'X91L':
        modes.append(('Live with modem data (charges possible)',
                      f'loglevel=4 {panel} androidboot.yogabook.modem=1'))
    for label, extra in modes:
        title = f'YB1-{model} - {label}'
        args = f'{common} {extra}'
        linux += f'"{title}" "{args}"\n'
        refind += f'''
menuentry "{title}" {{
    icon /EFI/BOOT/icons/os_linux.png
    volume "LINEAGE_PC"
    loader /lineage/kernel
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

    refind += """
menuentry "GRUB fallback" {
    icon /EFI/BOOT/icons/os_arch.png
    loader /EFI/BOOT/grubx64.efi
}
"""
    for name, data in [('EFI/BOOT/refind.conf', refind), ('boot/grub/grub.cfg', grub),
                       ('boot/grub/loopback.cfg', loop), ('lineage/refind_linux.conf', linux)]:
        path = root / name
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(data)
    (root / f'lineage/install-{model}-live.id').touch()


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    parser.add_argument('model', choices=('X91F', 'X91L'))
    parser.add_argument('root', type=Path)
    args = parser.parse_args()
    write_menus(args.model, args.root)
