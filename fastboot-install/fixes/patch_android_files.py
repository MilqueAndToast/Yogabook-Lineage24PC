# Change two of the build's own settings files for the YB1-X90F.
# usage: patch_android_files.py VENDOR_DIR OUT_DIR
import os, sys
src, out = sys.argv[1:]
def edit(name, *changes):
    t = open(f'{src}/{name}').read()
    for old, new in changes: assert t.count(old) == 1, (name, old); t = t.replace(old, new)
    os.makedirs(os.path.dirname(f'{out}/{name}'), exist_ok=True); open(f'{out}/{name}', 'w').write(t)

# load the sound and vibration driver before anything touches the pins it needs
mark = '# Pre-load Yoga Book SST & RT5677 audio modules'
edit('bin/pc-audio.sh', (mark, '''# YB1-X90: the firmware leaves out the codec and the vibration drivers. Must come before anything touches their pins.
# calibrate=1 calibrates the vibration motors at every start instead of using saved values, which buzzes for two seconds
insmod /vendor/lib/modules/yogabook-x90-audio.ko calibrate=0 2>/dev/null || true

''' + mark))

# photos in 3200x2400: allow the size, and files of up to 12 MB
last = '            <Limit  width="2592" height="1944" fpsBound="5.0" />\n'
edit('etc/external_camera_config.xml', (last, last + '            <Limit  width="3200" height="2400" fpsBound="30.0" />\n'),
     ('<MaxJpegBufferSize bytes="3145728"/> <!-- 3MB (~= 1080p YUV420) -->', '<MaxJpegBufferSize bytes="12582912"/>'))

# camera 100 is the rear one, 101 the front one; the file only lists 480p for both
sd = '''        <EncoderProfile quality="480p" fileFormat="mp4" duration="60">
            <Video codec="h264" bitRate="2500000" width="640" height="480" frameRate="30" />
            <Audio codec="aac" bitRate="128000" sampleRate="48000" channels="2" />
        </EncoderProfile>
'''
def profile(name, rate, w, h): return sd.replace('480p', name).replace('2500000', rate).replace('width="640" height="480"', f'width="{w}" height="{h}"')
hd = profile('720p', '5000000', 1280, 720); fhd = profile('1080p', '10000000', 1920, 1080)
head = '    <CamcorderProfiles cameraId="%s">\n' + sd
edit('etc/media_profiles_V1_0.xml', (head % 100, head % 100 + hd), (head % 101, head % 101 + hd + fhd))
