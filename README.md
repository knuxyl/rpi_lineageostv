# rpi_lineageostv
LineageOS 24.0 TV for Raspberry Pi

Stock (microg), Gapps Minimal, Gapps Full, and Google TV

Only Google TV variant was tested and confirmed working

AI Sloppified but works

VLC in all images, F-Droid and Aurora Store in stock image

Widevine L3

All rpi 5 optimization flags used (-mcpu, -flto, -O3, etc) and tested (no lto on kernel, problems)

Bluetooth, WiFi, USB confirmed working.

Kernel built with NVME PCIe support but not tested

HDMI-CEC support was built-in but not confirmed working

Custom Recents application, works just like android's, double tap home (configurable in settings) to activate. works like nvidia shield's old recents but updated and shows live preview.

On first startup the image automatically resizes the partitions to fill all available space

Just dd if=lineageos.img of=/dev/yourdisk status=progress


This was made for a christmas present for a family member, not the internet, so dont be mad if build system broken or that I didn't put enough effort into this repo.

(markdown dont like tree, i dont care to learn how to fix)
You will need vendor/ folder with
vendor/
├── apps/
│   ├── AuroraStore.apk
│   ├── F-Droid.apk
│   ├── FakeStore.apk
│   ├── GmsCore.apk
│   ├── GsfProxy.apk
│   └── VLC.apk
├── gapps/
│   ├── MindTheGapps-17.0.0-arm64-ATV-full-20261207_040709.zip
│   ├── MindTheGapps-17.0.0-arm64-ATV-gtv-20261207_041004.zip
│   └── MindTheGapps-17.0.0-arm64-ATV-minimal-20261207_040831.zip
└── widevine
    └── KonstaKANG-rpi-widevine-17.zip
