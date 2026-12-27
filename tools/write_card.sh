#!/bin/bash
# Write a content made by make_card.py to an SD card, after a backup. usage: sudo tools/write_card.sh card.img /dev/sdX
# First the part of the card that the PC can reach (520 MB) is saved to backup/. To get the old card back:
#   sudo sh -c 'zstd -dc backup/NAME.img.zst > /dev/sdX'       (or gzip -dc backup/NAME.img.gz)
# Refuses anything that is not a removable USB or SD card of at most 64 GB without a mounted partition.
set -euo pipefail
die() { echo "write_card.sh: $*" >&2; exit 1; }
[ $# = 2 ] || die 'usage: sudo tools/write_card.sh card.img /dev/sdX'
IMG=$(realpath "$1"); DEV=$(realpath "$2"); cd "$(dirname "$0")/.."
[ "$(id -u)" = 0 ] || die 'needs sudo'
[ -f "$IMG" ] && [ -b "$DEV" ] || die "no such file or device"
[ "$(lsblk -dno TYPE "$DEV")" = disk ] || die "$DEV is a partition: give the whole card"
[ "$(lsblk -dno RM "$DEV" | tr -d ' ')" = 1 ] || [[ $DEV == /dev/mmcblk* ]] || die "$DEV is not removable"
SIZE=$(blockdev --getsize64 "$DEV"); [ "$SIZE" -gt 520224768 ] && [ "$SIZE" -le 68719476736 ] || die "$DEV has $SIZE bytes: not a card of 1 to 64 GB"
[ -z "$(lsblk -no MOUNTPOINTS "$DEV" | tr -d ' \n')" ] || die "something on $DEV is mounted: unmount it first"
[ "$(blockdev --getro "$DEV")" = 0 ] || die "$DEV is write-protected"
[ "$(head -c 512 "$IMG" | tail -c 2 | od -An -tx1 | tr -d ' ')" = 55aa ] || die "$IMG is not a disk image"
echo "Card: $DEV, $(lsblk -dno MODEL "$DEV" | xargs), $((SIZE / 1000000)) MB. It holds:"; lsblk -o NAME,SIZE,FSTYPE,LABEL "$DEV"

mkdir -p backup; if command -v zstd > /dev/null; then Z=(zstd -q -T0) X=zst; else Z=(gzip -1) X=gz; fi
OLD=backup/$(lsblk -dno MODEL "$DEV" | xargs | tr -c 'A-Za-z0-9\n' _)-$(date +%Y%m%d-%H%M%S).img.$X
echo "1/3 saving its first 520 MB to $OLD"
dd if="$DEV" bs=1M count=520224768 iflag=count_bytes,fullblock status=none | tee >(sha256sum > "$OLD.sha256") | "${Z[@]}" -c > "$OLD"; sync
[ "$("${Z[0]}" -dc "$OLD" | wc -c)" = 520224768 ] || die 'the backup is not complete; nothing was written'
[ "$("${Z[0]}" -dc "$OLD" | sha256sum)" = "$(cat "$OLD.sha256")" ] || die 'the backup does not read back; nothing was written'
[ -z "${SUDO_UID:-}" ] || chown "$SUDO_UID:$SUDO_GID" backup "$OLD" "$OLD.sha256"
echo "2/3 writing $IMG"
dd if="$IMG" of="$DEV" bs=1M conv=fsync status=none
echo "3/3 reading it back"
blockdev --flushbufs "$DEV"; echo 3 > /proc/sys/vm/drop_caches
cmp -n "$(stat -c %s "$IMG")" "$IMG" "$DEV" || die 'the card does not hold what was written'
blockdev --rereadpt "$DEV" 2> /dev/null || true
echo "done: the card is ready ($(($(stat -c %s "$IMG") / 1000000)) MB written and compared)"
