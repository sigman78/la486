#!/bin/bash
# The files of a release -> build/release: the bitstream, an SD card image with free software only, the sources of what is on the card,
# the firmware of the ESP32-C6, the licenses, the checksums. Nothing is published here.
#   usage: release.sh FD13LITE.img [BITSTREAM.bit [FIRMWARE_BUILD_FOLDER]]      (dos/build.sh first; with the firmware IDF_PATH has to be set, for its licenses)
# Packages come from FreeDOS's repository and must have the checksums below: a changed one has to be looked at first.
set -e
IMG=$(realpath "$1"); BIT=${2:+$(realpath "$2")}; FW=${3:+$(realpath "$3")}; cd "$(dirname "$0")/.."; ROOT=$PWD; O=$ROOT/build/release; C=$ROOT/build/packages; mkdir -p $C
URL=https://www.ibiblio.org/pub/micro/pc-stuff/freedos/files/repositories
# on the card
ON='ace5462192e2ad47a52bb118a73fdef6914043aa3c9f6cb322334d96715d77a0 1.3/base/himemx.zip
97f529be6e3b7c986e8491a31ce152dcf74038e4f86a7dcf021dc8f1c97391bd 1.3/base/fdapm.zip
4090eb3b08a283cf3fc974c72ab6eb5105bf2b5f27e6bd8dfe6682bd0c3605d1 1.3/base/mem.zip
60bf30233f0ae5dafbcf26400faeb5bf00ac1d3182a293aa26df2959e64378fa 1.3/base/more.zip
582729981a967493f59f38b7d4464c1b1a6caa25f71c0a2fbf6dd9e3b782037b 1.3/base/edit.zip
33c43434964d2ae08cf868d5ea54760300588c9c2ea5e50e7936cecebf60fe52 1.3/base/xcopy.zip
63734a3570e4a4eb355d2c0cc6e986fa413a5ba2904bbea8b1db2f720a71583b 1.3/base/deltree.zip
546437f0abab7680ff36a792547497abbd76bab5cf14a2d7ffd4641182c72c6c 1.3/base/attrib.zip
ad900678441dd3a494d9e2919c2bcdd09e9eede1c0d2ff68d45fbb618c7fc924 1.3/base/fc.zip
0cefc8f61bcaf2fdf1ecaac8c991adef3dc958cb6966b0ad5be1519079d96f9c 1.3/base/find.zip
1002363b41025265609286e62cb2129a6b3564098c945ed7091c5c283398215d 1.3/base/move.zip
418c8700c9ab0ed79e0eed094140e7e4b08fd281bcca60a2b0cec3c90d1e83d3 1.3/base/tree.zip
862c65735b82c3d429476afbd9545ed6321cb648d597315e7fa353720c65f693 1.3/base/choice.zip
a891124cd5b13e8141778fcae718f3b2667b0a49727ce92b782ab11a8c4bb63a 1.3/base/ctmouse.zip
7cf15488e1d8ffd7eedf5cb6b809fe9eec1daf60d71d2f1e578afe2ca76e3917 1.3/unix/grep.zip
3beca581994900917471ea36a4049974ba1f9edee9c30bf03111d7ee5f1ed154 1.3/archiver/zip.zip
2e22a2a9d4f9b44737d907fb77740e01bd3acc82ec18a4c4b3070eb3192a05fe 1.3/archiver/unzip.zip
f9094975c61d03a5c3fffc778f49f46995d4a9ade0ec0c9b2e9750f987198f86 1.3/util/dos32a.zip
0bc98f44f85df84d594de8d730f3c2572b50725cbae0b533e247539a40dc1ecc 1.3/util/cwsdpmi.zip
83250b8b50eacb4bc63a03999a14f36f549594a924cbe6d1d674b04a82389e2d 1.3/games/flpybird.zip
af684a79c69055fe0c6ded90ae09f7dcecd29a3b637a90435bf8929e3dccb97d 1.3/games/vitetris.zip
c87f4f06ff1d9e4c001bd5adfb34440400f577aecff67285219cbdbb610853ee latest/games/kiloblas.zip
3496e15376bdf687e58ca03bc7f3832a819258a29e0672b6cd090e7852f75bc3 latest/games/freedoom.zip'
# kernel and shell are FD13LITE.img's own; these are their packages, for the sources
BASE='1efdba830a473891bf4c5c81e1858d86c247a0c2a03f00d69b5f40969c442905 1.3/base/kernel.zip
25fef0309e94e87b88b634452b780bd2821fb6d94b0d0e149ad97633ea7d6be7 1.3/base/freecom.zip'
get() { while read -r sum path; do f=$C/$(basename $path); [ -f $f ] || curl -sSfL -m 300 $URL/$path -o $f.part && { [ -f $f ] || mv $f.part $f; }
  echo "$sum  $f" | sha256sum -c --quiet || { echo "release.sh: $f is not the package that was checked"; exit 1; }; echo $f; done <<< "$1"; }
P=$(get "$ON"); B=$(get "$BASE")
rm -rf $O; mkdir -p $O/licenses
python3 tools/make_card.py --bare "$IMG" $O/la486-sdcard.img $P
python3 -I - $O $P $B <<'P'
# licenses/: of every package the license text and its record in FreeDOS's repository; packages.txt lists them
import os, re, sys, zipfile
out, lines = sys.argv[1], []
for p in sys.argv[2:]:
    n = os.path.basename(p)[:-4]
    with zipfile.ZipFile(p) as z:
        names = [i.filename for i in z.infolist() if not i.is_dir()]
        record = z.read(next(x for x in names if x.upper().endswith(f'APPINFO/{n.upper()}.LSM'))).decode('latin-1')
        get = lambda k: (re.search(rf'^\s*{k}:\s*(.*?)\s*$', record, re.I | re.M) or ['', '?'])[1]
        texts = [x for x in names if re.search(r'(^|/)(copying|licen[sc]e|cwsdpmi\.doc)[^/]*$|/licenses/[^/]+$', x, re.I) and not x.upper().startswith('SOURCE/')] \
            or [x for x in names if re.search(r'(^|/)(copying|licen[sc]e)[^/]*$', x, re.I)]
        if not any(x.upper().startswith('SOURCE/') for x in names):
            sys.exit(f'{n}: no source in the package')
        os.makedirs(f'{out}/licenses/{n}', exist_ok=True)
        open(f'{out}/licenses/{n}/{n}.lsm', 'w').write(record.replace('\r', ''))
        for x in texts:
            open(f'{out}/licenses/{n}/{os.path.basename(x)}', 'wb').write(z.read(x))
        lines.append(f"{n:10} {get('Version'):26} {get('Copying-Policy')}{'' if texts else ' (the text of the GPL: kernel/COPYING)'}")
open(f'{out}/licenses/packages.txt', 'w').write('What is on the SD card image besides la486\'s own programs (MIT). The sources are in la486-sdcard-sources.zip.\n'
    'This product uses DOS/32 Advanced DOS Extender technology.\n\n' + '\n'.join(sorted(lines)) + '\n')
P
mkdir $O/licenses/{la486,open486,pccfpga}; cp LICENSE $O/licenses/la486/; cp -r build/open486/{LICENSE,NOTICE,LICENSES} $O/licenses/open486/; cp rtl/pccfpga/LICENSE $O/licenses/pccfpga/
if [ -n "$FW" ]; then
  F=$O/la486-ble-esp32c6; mkdir -p $F/{bootloader,partition_table} $O/licenses/esp-idf
  cp $FW/la486-ble.bin $FW/flash_args $F/; cp $FW/bootloader/bootloader.bin $F/bootloader/; cp $FW/partition_table/partition-table.bin $F/partition_table/
  : "${IDF_PATH:?release.sh: IDF_PATH is not set}"; I=$O/licenses/esp-idf; c=$IDF_PATH/components
  cp $IDF_PATH/LICENSE $IDF_PATH/docs/en/COPYRIGHT.rst $I/; cp $c/bt/host/nimble/nimble/LICENSE $I/NimBLE-LICENSE; cp $c/bt/host/nimble/nimble/NOTICE $I/NimBLE-NOTICE
  cp $c/freertos/FreeRTOS-Kernel/LICENSE.md $I/FreeRTOS-LICENSE.md; cp $c/mbedtls/mbedtls/LICENSE $I/MbedTLS-LICENSE; cp $c/esp_phy/lib/LICENSE $I/esp_phy-LICENSE; cp $c/esp_coex/lib/LICENSE $I/esp_coex-LICENSE
  (cd $O; zip -q9r la486-ble-esp32c6.zip la486-ble-esp32c6); rm -r $F
fi
cd $O; mkdir la486-sdcard-sources; cp $P $B la486-sdcard-sources/; zip -q0r la486-sdcard-sources.zip la486-sdcard-sources; rm -r la486-sdcard-sources
zip -qr licenses.zip licenses; zip -q9 la486-sdcard.img.zip la486-sdcard.img
[ -z "$BIT" ] || cp "$BIT" la486-ulx3s-85f.bit
shopt -s nullglob; sha256sum *.bit *.zip > SHA256SUMS; ls -l | tail -n +2
