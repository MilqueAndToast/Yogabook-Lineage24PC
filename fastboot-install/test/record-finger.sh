#!/system/bin/sh
# record one real finger on the mousepad, starting at the first touch
cd /data/local/tmp; rm -f real.txt real-1.png real-2.png real.done
getevent -lt /dev/input/event10 > real.txt & g=$!
i=0; while [ $i -lt 2400 ] && [ ! -s real.txt ]; do sleep 1; i=$((i+1)); done
# keep the ">": "screencap -p name.png" without a folder makes Android's media scanner crawl the whole tablet
sleep 1; screencap -p > real-1.png; sleep 3; screencap -p > real-2.png; sleep 6; kill $g; echo ok > real.done
