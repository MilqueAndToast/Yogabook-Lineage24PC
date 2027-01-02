"""Configure a disposable copy of iso-build-32's mounted system.img."""
import argparse
import os
from pathlib import Path
import re
import subprocess
import sys
import tempfile

KIT = Path(__file__).resolve().parents[1] / 'fastboot-install'
MODEM = 'etc/init/pc-modemd.rc'
RADIO = 'etc/init/android.hardware.radio.xmm7260.rc'
SIM_READY = ('on property:gsm.sim.state=LOADED && property:init.svc.vendor.radio-xmm7260=running'
             ' && property:ro.boot.yogabook.modem=1')


def replace(path, pattern, replacement):
    # Preserve the inode, permissions and SELinux label.
    text, count = re.subn(pattern, replacement, path.read_text(), flags=re.MULTILINE)
    if count != 1:
        raise ValueError(f'unexpected {path.name} ({count} matches for {pattern})')
    path.write_text(text)


def live_defaults(system):
    vendor = system / 'vendor'
    replace(system / 'system_ext/etc/build.prop', r'^ro\.adb\.secure=0$', 'ro.adb.secure=1')
    pc = vendor / 'etc/init/hw/init.pc.rc'
    replace(pc, r'^on post-fs-data && property:ro\.boot\.pc\.adb=1\n(?:    .*\n)+', '')
    yoga = vendor / 'etc/init/init.yogabook.rc'
    replace(yoga, r'^on post-fs-data\n(?:    .*\n)+', '')
    replace(yoga, r'^service yogabook_erase_emmc .*\n(?:    .*\n)+', '')
    replace(yoga, r'^on property:ro\.boot\.pc\.live=1 && property:debug\.yogabook\.erase_emmc=.*\n(?:    .*\n?)+', '')
    for path in (vendor / 'bin/yogabook-erase-emmc.sh', vendor / 'etc/adb_keys',
                 system / 'product/etc/security/adb_keys'):
        path.unlink(missing_ok=True)
    script = vendor / 'bin/yogabook-fixes.sh'
    replace(script, r'^# Ensure pre-authorized ADB keys[^\n]*\n(?:.+\n)+', '')
    replace(script, r'^settings put global adb_enabled 1 .*\n', '')
    replace(script, r'^settings put global development_settings_enabled 1 .*\n', '')


def configure_radio(model, system):
    vendor = system / 'vendor'
    props = vendor / 'build.prop'
    if model == 'X91F':
        subprocess.run(['sh', '-ec', '. "$1"; B= wifi_only "$2" apply', 'wifi',
                        KIT / 'startup/wifi-only.sh', system], check=True)
        subprocess.run([sys.executable, '-I', KIT / 'fixes/patch_android_files.py',
                        '--wifi-only', vendor, vendor], check=True)
        for key in ('ro.telephony.sim_slots.count', 'telephony.active_modems.max_count',
                    'ro.telephony.default_network', 'ro.com.android.mobiledata',
                    'net.tethering.noprovisioning'):
            replace(props, '^' + re.escape(key) + r'=.*\n', '')
    elif model == 'X91L':
        # iso-build-32 starts two clients on the same MBIM channel at boot.
        # Keep the release socket and wait for SIM readiness before the second.
        modem = vendor / MODEM
        replace(modem, r'^service pc-modemd /vendor/bin/pc-modemd$', r'\g<0>\n    disabled')
        # The other rc already starts the daemon. Gate that trigger too.
        # Its route helper is absent from the ISO and hardcodes one carrier's gateway.
        radio = vendor / RADIO
        replace(radio, r'^on property:gsm\.sim\.state=LOADED && property:init\.svc\.vendor\.radio-xmm7260=running$',
                SIM_READY)
        replace(radio, r'^# Configure routes after pc-modemd connects\n'
                       r'on property:vendor\.pc\.modem\.state=connected\n'
                       r'    exec .*pc-modem-route\.sh .*$', '')
        replace(props, r'^ro\.com\.android\.mobiledata=true$', 'ro.com.android.mobiledata=false')
    else:
        raise ValueError('unknown model')


def add_file(src, dest, label, mode):
    if dest.is_symlink() or dest.exists():
        raise ValueError(f'unexpected existing file {dest}')
    dest.write_bytes(src.read_bytes())
    dest.chmod(mode)
    os.chown(dest, 0, 2000 if mode == 0o755 else 0)
    os.setxattr(dest, 'security.selinux', f'u:object_r:{label}:s0\0'.encode())


def services(vendor, drivers):
    here = Path(__file__).resolve().parent
    for name in ['owner', 'fold'] + (['thermal'] if drivers else []):
        folder = KIT / 'fixes' / name
        script = f'yogabook-{name}.sh'
        rc = f'yogabook-{name}.rc'
        add_file((here if name == 'fold' else folder) / script,
                 vendor / 'bin' / script, 'vendor_file', 0o755)
        add_file(folder / rc, vendor / 'etc/init' / rc, 'vendor_configs_file', 0o644)
    add_file(KIT / 'test/check-hardware.sh', vendor / 'bin/yogabook-check',
             'vendor_file', 0o755)


def peripherals(vendor):
    fixes = KIT / 'fixes'
    subprocess.run([sys.executable, '-I', fixes / 'patch_android_files.py',
                    '--jack-only', vendor, vendor], check=True)
    add_file(fixes / 'sound/yogabook-jack.sh', vendor / 'bin/yogabook-jack.sh', 'vendor_file', 0o755)
    add_file(fixes / 'sound/yogabook-jack.rc', vendor / 'etc/init/yogabook-jack.rc', 'vendor_configs_file', 0o644)
    handler = vendor / 'bin/halo-keyboard-handler'
    with tempfile.TemporaryDirectory() as tmp:
        patched = Path(tmp) / 'handler'
        subprocess.run([sys.executable, '-I', fixes / 'patch_halo.py', handler, patched], check=True)
        handler.write_bytes(patched.read_bytes())
    add_file(fixes / 'Halo_Keyboard_Touchpad.idc', vendor / 'usr/idc/Halo_Keyboard_Touchpad.idc',
             'vendor_file', 0o644)


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    parser.add_argument('model', choices=('X91F', 'X91L'))
    parser.add_argument('mount', type=Path)
    parser.add_argument('--drivers', action='store_true')
    args = parser.parse_args()
    if not args.mount.is_mount() or args.mount.resolve() == Path('/'):
        sys.exit('expected a separately mounted system image')
    system = args.mount / 'system'
    live_defaults(system)
    configure_radio(args.model, system)
    peripherals(system / 'vendor')
    services(system / 'vendor', args.drivers)
