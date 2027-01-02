# Adapt the build's own files for the YB1-X90F or selected shared fixes.
# usage: patch_android_files.py [--wifi-only|--jack-only|--camera-only] VENDOR_DIR OUT_DIR
import os, sys
from copy import deepcopy
import xml.etree.ElementTree as ET
if len(sys.argv) != 3 and (len(sys.argv) != 4 or sys.argv[1] not in ('--wifi-only', '--jack-only', '--camera-only')):
    sys.exit('expected [--wifi-only|--jack-only|--camera-only] VENDOR_DIR OUT_DIR')
wifi_only = sys.argv[1] == '--wifi-only'
src, out = sys.argv[-2:]
def edit(name, *changes):
    t = open(f'{src}/{name}').read()
    for old, new in changes: assert t.count(old) == 1, (name, old); t = t.replace(old, new)
    os.makedirs(os.path.dirname(f'{out}/{name}'), exist_ok=True); open(f'{out}/{name}', 'w').write(t)

def patch_jack():
    # The ISO has HDMI and no mmap ports. The checked-in device tree is the other
    # way round. Reuse each image's actual speaker profile and capture routes.
    policy = 'etc/primary_audio_policy_configuration.xml'
    text = open(f'{src}/{policy}').read()
    module = ET.fromstring(text, parser=ET.XMLParser(target=ET.TreeBuilder(insert_comments=True)))
    ports, routes = module.find('devicePorts'), module.find('routes')
    speaker = ports.find("devicePort[@tagName='Speaker']")
    playback = routes.find("route[@sink='Speaker']")
    if speaker is None or playback is None or routes.find("route[@sink='primary input'][@sources='Built-In Mic']") is None:
        raise ValueError('unrecognized primary audio policy')
    for name in ('Wired Headphone', 'Wired Headset'):
        port, route = deepcopy(speaker), deepcopy(playback)
        port.set('tagName', name)
        port.set('type', 'AUDIO_DEVICE_OUT_' + name.upper().replace(' ', '_'))
        route.set('sink', name)
        ports.append(port)
        routes.append(route)
    ET.SubElement(ports, 'devicePort', tagName='Headset Mic', type='AUDIO_DEVICE_IN_WIRED_HEADSET', role='source')
    for route in routes.findall("route[@sources='Built-In Mic']"):
        route.set('sources', 'Built-In Mic,Headset Mic')
    ET.indent(module, space='    ')
    os.makedirs(f"{out}/etc", exist_ok=True)
    with open(f'{out}/{policy}', 'w') as f:
        f.write(text[:text.index('<module ')] + ET.tostring(module, encoding='unicode') + '\n')

    # Restore an already inserted headset each time the original mixer setup resets the switches.
    ready = 'log_kmsg "Audio hardware successfully configured'
    edit('bin/yogabook_audio_init.sh',
         (ready, '/system/bin/sh /vendor/bin/yogabook-jack.sh --once || true\n' + ready))

def patch_camera():
    # photos in 3200x2400: allow the size, and files of up to 12 MB
    last = '            <Limit  width="2592" height="1944" fpsBound="5.0" />\n'
    edit('etc/external_camera_config.xml', (last, last + '            <Limit  width="3200" height="2400" fpsBound="30.0" />\n'),
         ('<MaxJpegBufferSize bytes="3145728"/> <!-- 3MB (~= 1080p YUV420) -->', '<MaxJpegBufferSize bytes="12582912"/>'))

    # ISO camera profiles 100 and 101; the file only lists 480p for both
    sd = '''        <EncoderProfile quality="480p" fileFormat="mp4" duration="60">
            <Video codec="h264" bitRate="2500000" width="640" height="480" frameRate="30" />
            <Audio codec="aac" bitRate="128000" sampleRate="48000" channels="2" />
        </EncoderProfile>
'''
    def profile(name, rate, w, h): return sd.replace('480p', name).replace('2500000', rate).replace('width="640" height="480"', f'width="{w}" height="{h}"')
    hd = profile('720p', '5000000', 1280, 720); fhd = profile('1080p', '10000000', 1920, 1080)
    head = '    <CamcorderProfiles cameraId="%s">\n' + sd
    edit('etc/media_profiles_V1_0.xml', (head % 100, head % 100 + hd), (head % 101, head % 101 + hd + fhd))

if sys.argv[1] == '--camera-only':
    patch_camera()
    sys.exit(0)

if sys.argv[1] == '--jack-only':
    patch_jack()
    sys.exit(0)

# This fastboot kit targets the Wi-Fi X90F only. Leave the shared ISO unchanged.
bringup = 'bin/yogabook-fixes.sh'
script = open(f'{src}/{bringup}').read()
start = script.index('# Keep xHCI (0000:00:14.0) awake for XMM7260')
end = script.index('log "Yoga Book post-boot bringup completed."', start)
edit(bringup, (script[start:end], ''))
if wifi_only:
    sys.exit(0)

# load the sound and vibration driver before anything touches the pins it needs
mark = '# Pre-load Yoga Book SST & RT5677 audio modules'
edit('bin/pc-audio.sh', (mark, '''# YB1-X90: the firmware leaves out the codec and the vibration drivers. Must come before anything touches their pins.
# calibrate=1 calibrates the vibration motors at every start instead of using saved values, which buzzes for two seconds
/system/bin/sh /vendor/bin/yogabook-audio-load.sh calibrate=0 || true

''' + mark))

patch_camera()
patch_jack()
