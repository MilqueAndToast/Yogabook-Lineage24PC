"""Patch the checked-in inputs as a dry run, using a fixture for the ISO-only media profiles."""
import shutil
import subprocess
import sys
import tempfile
import xml.etree.ElementTree as ET
from pathlib import Path

here = Path(__file__).resolve().parents[1]
tree = here.parent / 'upstream_device_tree'
vendor = here.parent / 'overlays/system/vendor'
with tempfile.TemporaryDirectory() as tmp:
    src, out = Path(tmp) / 'vendor', Path(tmp) / 'patched'
    (src / 'etc').mkdir(parents=True)
    (src / 'bin').mkdir()
    for name in ('pc-audio.sh', 'yogabook_audio_init.sh', 'yogabook-fixes.sh'):
        shutil.copy(vendor / 'bin' / name, src / 'bin')
    policy = 'etc/primary_audio_policy_configuration.xml'
    shutil.copy(tree / 'audio' / Path(policy).name, src / policy)
    shutil.copy(tree / 'camera/external_camera_config.xml', src / 'etc')
    (src / 'etc/media_profiles_V1_0.xml').write_text(''.join(
        f'''    <CamcorderProfiles cameraId="{num}">
        <EncoderProfile quality="480p" fileFormat="mp4" duration="60">
            <Video codec="h264" bitRate="2500000" width="640" height="480" frameRate="30" />
            <Audio codec="aac" bitRate="128000" sampleRate="48000" channels="2" />
        </EncoderProfile>
    </CamcorderProfiles>
''' for num in (100, 101)))
    subprocess.run([sys.executable, here / 'fixes/patch_android_files.py', src, out], check=True)
    camera = Path(tmp) / 'camera'
    subprocess.run([sys.executable, '-I', here / 'fixes/patch_android_files.py',
                    '--camera-only', src, camera], check=True)
    assert sorted(p.relative_to(camera).as_posix() for p in camera.rglob('*') if p.is_file()) == [
        'etc/external_camera_config.xml', 'etc/media_profiles_V1_0.xml']
    for file in (camera / 'etc').iterdir():
        assert file.read_bytes() == (out / 'etc' / file.name).read_bytes()
    for script in (out / 'bin').iterdir():
        subprocess.run(['sh', '-n', script], check=True)
    bringup = (out / 'bin/yogabook-fixes.sh').read_text()
    assert 'cdc-wdm' not in bringup and '00:14.0/power/control' not in bringup
    assert 'cmd wifi' in bringup and 'bringup completed' in bringup
    audio = (out / 'bin/pc-audio.sh').read_text()
    assert audio.index('yogabook-audio-load.sh') < audio.index('# Pre-load Yoga Book')
    assert 'yogabook-jack.sh --once' in (out / 'bin/yogabook_audio_init.sh').read_text()
    module = ET.parse(out / policy)
    assert module.findtext('defaultOutputDevice') == 'Speaker'
    ports = {p.get('tagName'): p.get('type') for p in module.findall('devicePorts/devicePort')}
    routes = {r.get('sink'): r.get('sources') for r in module.findall('routes/route')}
    for name in ('Wired Headphone', 'Wired Headset'):
        assert ports[name] == 'AUDIO_DEVICE_OUT_' + name.upper().replace(' ', '_')
        assert routes[name] == routes['Speaker']
    assert ports['Headset Mic'] == 'AUDIO_DEVICE_IN_WIRED_HEADSET'
    for name in ('primary input', 'mmap_no_irq_in'):
        assert routes[name] == 'Built-In Mic,Headset Mic'
    assert 'Wired Headset' not in [e.text for e in module.findall('attachedDevices/item')]
    # The shipped ISO lacks mmap ports and carries an explicit speaker profile.
    root = ET.parse(src / policy)
    for path, match in (('mixPorts', 'mixPort'), ('routes', 'route')):
        parent = root.find(path)
        for entry in parent.findall(match):
            if 'mmap_no_irq_in' in entry.attrib.values() or entry.get('name') == 'mmap_no_irq_out':
                parent.remove(entry)
    root.find("routes/route[@sink='Speaker']").set('sources', 'primary output,compressed_offload')
    ET.SubElement(root.find("devicePorts/devicePort[@tagName='Speaker']"), 'profile', samplingRates='44100 48000')
    root.write(src / policy)
    subprocess.run([sys.executable, here / 'fixes/patch_android_files.py', src, out], check=True)
    assert 'mmap_no_irq' not in (out / policy).read_text()
    root = ET.parse(out / policy)
    assert root.find("devicePorts/devicePort[@tagName='Wired Headphone']/profile").get('samplingRates') == '44100 48000'
    # Fresh installs patch only the bring-up script in place. The boot payload
    # must produce identical bytes so already-updated systems stay read-only.
    subprocess.run([sys.executable, here / 'fixes/patch_android_files.py', '--wifi-only', src, src], check=True)
    assert (src / 'bin/yogabook-fixes.sh').read_text() == bringup
    assert (src / 'bin/pc-audio.sh').read_bytes() == (vendor / 'bin/pc-audio.sh').read_bytes()
print('Vendor file checks passed')
