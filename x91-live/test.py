"""Small host tests. No mounts or tablet required."""
from pathlib import Path
import re
import shutil
import subprocess
import tempfile
import unittest
from unittest.mock import patch

from configure import KIT, MODEM, RADIO, SIM_READY, configure_radio, live_defaults, services
from menus import write_menus

HERE = Path(__file__).resolve().parent
ROOT = HERE.parent
VENDOR = ROOT / 'overlays/system/vendor'
GUARD = (HERE / 'init').read_text().split('B=/bin/busybox')[0]
RADIO_FILES = [MODEM, RADIO, 'etc/vintf/manifest/android.hardware.radio.xmm7260.xml',
               'etc/permissions/android.hardware.telephony.data.xml']


def accepted(model, product, cmdline, shell=('sh',), install_id=''):
    return subprocess.run([*shell, '-c', GUARD + '\nmodel=$1; product=$2; cmdline=$3; install_id=$4; check_live',
                           'guard', model, product, cmdline, install_id]).returncode == 0


class Profiles(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name)

    def test_menus(self):
        for model, other in [('X91F', 'X91L'), ('X91L', 'X91F')]:
            image = self.root / model
            write_menus(model, image)
            self.assertTrue((image / f'lineage/install-{model}-live.id').is_file())
            product = 'Lenovo YB1-' + model
            for name in ('boot/grub/grub.cfg', 'boot/grub/loopback.cfg',
                         'lineage/refind_linux.conf', 'EFI/BOOT/refind.conf'):
                menu = (image / name).read_text()
                self.assertNotRegex(menu, r'(?i)erase|persist|adb|X90|'+other)
                commands = re.findall(r'androidboot.hardware=[^"\n]+', menu)
                self.assertEqual(len(commands), 5 if model == 'X91L' else 4)
                self.assertNotIn('yogabook.modem', commands[0])
                self.assertEqual(menu.count('androidboot.yogabook.modem=1'), int(model == 'X91L'))
                for args in commands:
                    self.assertTrue(accepted(model, product, args))
                    self.assertFalse(accepted(other, 'Lenovo YB1-' + other, args))
            for bad in ('', 'Lenovo YB1-X90F', 'Lenovo YB1-' + other, product + 'extra'):
                self.assertFalse(accepted(model, bad, args))
            for bad in ('pc.live=0', 'pc.erase_install_emmc=1', 'pc.persist=1',
                        'pc.src=other', 'pc.id=live', 'androidboot.pc.adb=1'):
                self.assertFalse(accepted(model, product, args + ' ' + bad))
            for required in ('pc.live=1', 'pc.src=lineage', f'pc.id={model}-live'):
                self.assertFalse(accepted(model, product, args.replace(' '+required, '')))

    def test_portable(self):
        for model in ('X91F', 'X91L'):
            product = 'Lenovo YB1-' + model
            marker = model + '-' + 'a' * 32
            image = self.root / model
            write_menus(model, image, marker)
            menu = (image / 'EFI/BOOT/refind.conf').read_text()
            self.assertNotRegex(menu, 'volume |GRUB|LINEAGE_PC|erase|adb')
            commands = re.findall(r'androidboot.hardware=[^"\n]+', menu)
            self.assertIn(' pc.live=0 ', commands[0])
            self.assertEqual(sum(' pc.live=1 ' in cmd for cmd in commands), 1)
            self.assertNotIn('yogabook.modem', commands[0])
            for cmd in commands:
                self.assertTrue(accepted(model, product, cmd, install_id=marker))
                self.assertFalse(accepted(model, product, cmd))
                self.assertFalse(accepted(model, product, cmd, install_id=model + '-' + 'b'*32))
                self.assertFalse(accepted(model, product, cmd + ' pc.id=live', install_id=marker))
                self.assertFalse(accepted(model, product, cmd + ' pc.live=0', install_id=marker))
                self.assertFalse(accepted(model, product, cmd + ' pc.erase_install_emmc=1', install_id=marker))
            self.assertTrue(all('initcall_blacklist=' in cmd for cmd in commands[:-1]))
            self.assertNotIn('initcall_blacklist=', commands[-1])
            if model == 'X91F':
                self.assertFalse(accepted(model, product, commands[0] + ' androidboot.yogabook.modem=1',
                                          install_id=marker))
            with self.assertRaises(ValueError):
                write_menus(model, image, model + '-live')

    def test_services(self):
        for drivers in (False, True):
            vendor = self.root / str(drivers)
            (vendor / 'bin').mkdir(parents=True)
            (vendor / 'etc/init').mkdir(parents=True)
            with patch('configure.os.chown'), patch('configure.os.setxattr'):
                services(vendor, drivers)
                with self.assertRaises(ValueError):
                    services(vendor, drivers)
            for name in ('owner', 'fold', 'thermal'):
                for path in (f'bin/yogabook-{name}.sh', f'etc/init/yogabook-{name}.rc'):
                    self.assertEqual((vendor / path).is_file(), drivers or name != 'thermal')
            self.assertEqual((vendor / 'bin/yogabook-fold.sh').read_bytes(),
                             (HERE / 'yogabook-fold.sh').read_bytes())
            self.assertTrue((vendor / 'bin/yogabook-check').stat().st_mode & 0o111)

    def test_builder_refuses_invalid_inputs(self):
        out = self.root / 'out'
        for args in (['X90F', __file__, out], ['X91F', __file__, out, self.root],
                     ['X91L', __file__, out, self.root, '--erase']):
            result = subprocess.run(['bash', HERE / 'build.sh', *args], capture_output=True)
            self.assertNotEqual(result.returncode, 0)
            self.assertFalse(out.exists())

    def test_unknown(self):
        with self.assertRaises(ValueError):
            write_menus('X90F', self.root)
        with self.assertRaises(ValueError):
            configure_radio('', self.root)
        self.assertEqual(list(self.root.iterdir()), [])

    def fixture(self):
        vendor = self.root / 'vendor'
        for path in ('bin', 'etc/init/hw', 'etc/vintf/manifest', 'etc/permissions'):
            (vendor / path).mkdir(parents=True)
        for name in ('etc/init/init.yogabook.rc', 'bin/yogabook-fixes.sh'):
            shutil.copy(VENDOR / name, vendor / name)
        shutil.copy(ROOT / 'upstream_device_tree/rootdir/init.pc.rc', vendor / 'etc/init/hw')
        for name in RADIO_FILES:
            (vendor / name).write_text('fixture\n')
        shutil.copy(VENDOR / RADIO, vendor / RADIO)
        (vendor / MODEM).write_text('service pc-modemd /vendor/bin/pc-modemd\n    class late_start\n')
        props = (ROOT / 'build_yogabook_pc_iso.sh').read_text().split('<< "EOFPROPS"')[1]
        (vendor / 'build.prop').write_text(props.split('\n', 1)[1].split('EOFPROPS')[0])
        (self.root / 'product/overlay').mkdir(parents=True)
        for part in ('Framework', 'Settings'):
            (self.root / f'product/overlay/PcTelephony{part}Overlay.apk').touch()
        (self.root / 'system_ext/etc').mkdir(parents=True)
        (self.root / 'system_ext/etc/build.prop').write_text('ro.adb.secure=0\n')
        (vendor / 'bin/yogabook-erase-emmc.sh').touch()
        (vendor / 'etc/adb_keys').touch()
        return vendor

    def test_shared(self):
        vendor = self.fixture()
        live_defaults(self.root)
        self.assertFalse((vendor / 'etc/adb_keys').exists())
        self.assertFalse((vendor / 'bin/yogabook-erase-emmc.sh').exists())
        self.assertEqual((self.root / 'system_ext/etc/build.prop').read_text(), 'ro.adb.secure=1\n')
        yoga = (vendor / 'etc/init/init.yogabook.rc').read_text()
        self.assertNotRegex(yoga, 'erase_emmc|adb')
        self.assertIn('start yogabook_halo', yoga)
        self.assertIn('start yogabook_fixes', yoga)
        self.assertNotIn('setprop service.adb.tcp.port', (vendor / 'etc/init/hw/init.pc.rc').read_text())
        script = (vendor / 'bin/yogabook-fixes.sh').read_text()
        self.assertNotIn('adb_', script)
        self.assertIn('cmd wifi', script)
        self.assertIn('cdc-wdm0', script)

    def test_wifi(self):
        vendor = self.fixture()
        live_defaults(self.root)
        configure_radio('X91F', self.root)
        for name in RADIO_FILES:
            self.assertFalse((vendor / name).exists())
        self.assertFalse(list((self.root / 'product/overlay').iterdir()))
        self.assertNotRegex((vendor / 'build.prop').read_text(), 'telephony|mobiledata|tethering')
        self.assertIn('orientation', (vendor / 'build.prop').read_text())
        self.assertNotIn('cdc-wdm', (vendor / 'bin/yogabook-fixes.sh').read_text())

    def test_lte(self):
        vendor = self.fixture()
        live_defaults(self.root)
        configure_radio('X91L', self.root)
        for name in RADIO_FILES:
            self.assertTrue((vendor / name).exists())
        self.assertEqual(len(list((self.root / 'product/overlay').iterdir())), 2)
        rc = (vendor / MODEM).read_text()
        self.assertIn('    disabled\n', rc)
        self.assertNotIn('start pc-modemd', rc)
        radio = (vendor / RADIO).read_text()
        self.assertIn(SIM_READY + '\n    start pc-modemd', radio)
        self.assertNotIn('pc-modem-route.sh', radio)
        self.assertIn('ro.com.android.mobiledata=false', (vendor / 'build.prop').read_text())
        self.assertIn('cdc-wdm0', (vendor / 'bin/yogabook-fixes.sh').read_text())

    def test_jack_hardware(self):
        # Exercise the real card probe with a mock DMI tree and a renumbered card.
        script = (KIT / 'fixes/sound/yogabook-jack.sh').read_text()
        probe = script[script.index('find_card()'):script.index('mix()')]
        for path in ('/sys/', '/proc/', '/dev/'):
            probe = probe.replace(path, '.' + path)
        probe = probe.replace('[ -c ', '[ -f ')
        for path in ('sys/class/dmi/id', 'proc/asound/card2', 'dev/snd'):
            (self.root / path).mkdir(parents=True)
        (self.root / 'dev/snd/controlC2').touch()
        product = self.root / 'sys/class/dmi/id/product_name'
        card = self.root / 'proc/asound/card2/id'

        def found():
            return subprocess.run(['sh', '-c', probe + 'find_card && [ "$card" = 2 ]'],
                                  cwd=self.root).returncode == 0

        card.write_text('chtrt5677\n')
        for name in ('Lenovo YB1-X91F', 'Lenovo YB1-X91L'):
            product.write_text(name + '\n')
            self.assertTrue(found())
        card.write_text('HDMI\n')
        self.assertFalse(found())
        card.write_text('chtrt5677\n')
        product.write_text('Lenovo YB1-X90F\n')
        self.assertFalse(found())
        (self.root / 'sys/bus/platform/devices/yogabook-x90-audio').mkdir(parents=True)
        self.assertTrue(found())

    def test_jack_only(self):
        vendor = self.fixture()
        shutil.copy(VENDOR / 'bin/yogabook_audio_init.sh', vendor / 'bin')
        shutil.copy(ROOT / 'upstream_device_tree/audio/primary_audio_policy_configuration.xml', vendor / 'etc')
        out = self.root / 'out'
        subprocess.run(['python3', '-I', KIT / 'fixes/patch_android_files.py',
                        '--jack-only', vendor, out], check=True)
        self.assertEqual({str(p.relative_to(out)) for p in out.rglob('*') if p.is_file()},
                         {'bin/yogabook_audio_init.sh', 'etc/primary_audio_policy_configuration.xml'})
        self.assertIn('Wired Headphone', (out / 'etc/primary_audio_policy_configuration.xml').read_text())


if __name__ == '__main__':
    unittest.main()
