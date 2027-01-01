#!/usr/bin/env python3
"""Make the content of an SD card for the PC: a bootable FreeDOS disk of about 500 MB with games on it.

  make_card.py [--bare] FD13LITE.img card.img [PACKAGE.zip | FOLDER | NAME=FOLDER | FILE ...]

FD13LITE.img is in FD13-LiteUSB.zip (https://www.freedos.org/download/): its boot sectors, kernel, shell and tools are
used; with --bare only its boot sectors, kernel and shell. The rest is what else should be on it:

  PACKAGE.zip   a package of FreeDOS's repository (https://www.ibiblio.org/pub/micro/pc-stuff/freedos/files/repositories/latest/),
                or a zip of DJGPP's. Its GAMES and SOUND folders go to C:\\GAMES and C:\\SOUND, its BIN folder to
                C:\\FREEDOS\\BIN, which is on the PATH. Documents and source code stay out.
  FOLDER        goes to C:\\GAMES\\ITSNAME
  NAME=FOLDER   goes to C:\\NAME
  FILE          goes to C:\\FREEDOS\\BIN

Programs that are on the card can be started by one word (C:\\BAT); the PC lists them when it starts. Our own DOS programs are added
if dos/build.sh has made them.

Many 32-bit programs need a DOS extender. These three serve nearly all of them:

  util/dos32a.zip of the repository above      DOS/32A, also stored as DOS4GW.EXE for programs that ask for that
  https://www.delorie.com/pub/djgpp/current/v2misc/csdpmi7b.zip      CWSDPMI, for programs made with DJGPP
  bin/emu387.dxe out of .../current/v2/djdev205.zip there            DJGPP's x87 emulator: this PC has no x87

card.img ends after the last file, so that it is quick to write; the partition is larger than the file. To write it, with
the card's own device name (it ERASES the card):

  sudo dd if=card.img of=/dev/sdX bs=4M conv=fsync status=progress
"""
import argparse
import os
import struct
import sys
import time
import zipfile

SECTOR, HEADS, TRACK, CYLINDERS = 512, 16, 63, 1008
START, PER_CLUSTER, ROOT_ENTRIES = 63, 16, 512          # the partition's first sector; 8 KB clusters

STARTUP = r"""@echo off
SET DOSDIR=C:\FREEDOS
SET PATH=C:\FREEDOS\BIN;C:\BAT;C:\VC;C:\TP;C:\SOUND\OPENCP
SET NLSPATH=C:\FREEDOS\NLS
SET TEMP=C:\TEMP
SET DIRCMD=/P /OGN /Y
SET BLASTER=A220 I5 D1 H5 T6
SET EMU387=C:\FREEDOS\BIN\EMU387.DXE
PROMPT $p$g
alias reboot=fdapm warmboot
ver
if exist C:\FREEDOS\BIN\NOVESA.COM NOVESA
if exist C:\FREEDOS\BIN\SHOT.COM SHOT
if exist C:\BAT\HELLO.BAT call C:\BAT\HELLO.BAT
"""
CONFIG = r"""!COUNTRY=001,858:\FREEDOS\BIN\COUNTRY.SYS
!LASTDRIVE=Z
!BUFFERS=20
!FILES=40
DOS=HIGH
DEVICE=\FREEDOS\BIN\HIMEMX.EXE
SHELLHIGH=\FREEDOS\BIN\COMMAND.COM \FREEDOS\BIN /E:2048 /P=\FDAUTO.BAT
"""

# What can be started by one word from anywhere: a small batch file in C:\BAT, for each program that is on the disk.
START_FILES = [('Games', [
    ('kilo', r'GAMES\KILOBLAS', 'KILO.BAT'), ('bird', r'GAMES\FLPYBIRD', 'FLPYBIRD.COM'), ('tetris', r'GAMES\VITETRIS', 'TETRIS.EXE'),
    ('doom', r'GAMES\DOOM', 'DOOM.EXE'), ('freedoom', r'GAMES\FREEDOOM\PHASE1', 'SMMU.EXE'), ('heretic', r'GAMES\HERETIC', 'HERETIC.EXE'),
    ('wolf', r'GAMES\WOLF3D', 'WOLF3D.EXE'), ('sc2', r'GAMES\SC2DEMO', 'SC2_DEMO.EXE')]),
    ('', [('raptor', r'GAMES\RAPTOR', 'RAP.EXE'), ('tyrian', r'GAMES\TYRIAN', 'TYRIAN.EXE'), ('duke2', r'GAMES\DUKE2', 'NUKEM2.EXE'),
    ('jazz', r'GAMES\JAZZ', 'JAZZ.EXE'), ('omf', r'GAMES\OMF', 'OMF.EXE'), ('pinball', r'GAMES\PINBALL', 'PINBALL.EXE'),
    ('xargon', r'GAMES\XARGON', 'XARGON.BAT')]),
    ('SVGA', [('wing', r'GAMES\WING', 'WING.EXE'), ('snake', r'GAMES\EWSNAKE', 'EWSNAKE.EXE')]),
    ('Need a mouse', [('blkdrop', r'GAMES\BLKDROP', 'BLKDROP.EXE')]),
    ('Music', [('play', 'MUSIC', r'C:\SOUND\OPENCP\CP.EXE')]),
    ('Tools', [('vc', None, r'C:\VC\VC.COM'), ('tp', None, r'C:\TP\TURBO.EXE')]),
    ('Benchmarks', [
    ('topbench', r'BENCH\TOPBENCH', 'TOPBENCH.EXE'), ('3dbench', r'BENCH\3DBENCH', '3DBENCH.EXE'), ('3dbench2', r'BENCH\3DBENCH2', '3DBENCH2.EXE'),
    ('pcpbench', r'BENCH\PCPBENCH', 'PCPBENCH.EXE'), ('cachechk', r'BENCH\CACHECHK', 'CACHECHK.EXE'), ('chkcpu', r'BENCH\CHKCPU', 'CHKCPU.EXE'),
    ('speedsys', r'BENCH\SPEEDSYS', 'SPEEDSYS.EXE'), ('stbench', r'BENCH\STBENCH', 'STBNCH21.EXE'),
    ('coremark', None, r'C:\BENCH\COREMARK\COREMARK.EXE'), ('gfxbench', r'BENCH\GFXBENCH', 'GFXBENCH.EXE')])]


# Expanded memory only while it is wanted: with Jemm loaded DOS runs in virtual 8086 mode, which not all programs take. Without I= it finds
# no place for its page frame, and programs then write over the BIOS's data.
EMS = r"""@echo off
if "%1"=="off" goto off
if "%1"=="OFF" goto off
JEMM386 LOAD I=D000-DFFF
goto end
:off
JEMM386 UNLOAD
:end
"""


def start_files(there):
    """NAME.BAT -> text, for the programs that there(path) knows; HELLO.BAT lists them at the start."""
    out, hello = {}, '@echo off\necho.\n'
    for title, programs in START_FILES:
        names = []
        for name, folder, program in programs:
            if there(program[3:] if program[1] == ':' else folder + '\\' + program):
                run = ('call ' if program.endswith('.BAT') else '') + program + ' %1 %2 %3 %4 %5 %6 %7 %8 %9\n'
                out[name.upper() + '.BAT'] = '@echo off\n' + (f'C:\ncd \\{folder}\n{run}cd \\\n' if folder else run)
                names.append(name)
        if title == 'Tools' and there(r'FREEDOS\BIN\CTMOUSE.EXE') and there(r'FREEDOS\BIN\KEYMOUSE.COM'):
            out['MOUSE.BAT'] = '@echo off\nKEYMOUSE %1 %2\nCTMOUSE /3\n'  # F11 or F12, and a speed; /3: three buttons
            names.append('mouse')
        if title == 'Tools' and there(r'FREEDOS\BIN\JEMM386.EXE'):
            out['EMS.BAT'] = EMS
            names.append('ems')
        if names:
            hello += f'echo {title + ":" if title else "":14}{"  ".join(names)}\n'
    out['HELLO.BAT'] = hello + 'echo.\n'
    return {n: File(t.replace('\n', '\r\n').encode()) for n, t in out.items()}


class File:
    def __init__(self, data, stamp=None, attributes=0x20):
        self.data, self.attributes = data, attributes
        t = stamp or time.localtime()[:6]
        year = min(max(t[0], 1980), 2107)
        self.time = t[3] << 11 | t[4] << 5 | t[5] // 2
        self.date = (year - 1980) << 9 | t[1] << 5 | t[2]


def read_fat16(image):
    """The first partition's files as nested dictionaries, by 11-character names; and the two boot sectors."""
    start = struct.unpack_from('<I', image, 0x1BE + 8)[0] * SECTOR
    boot = image[start:start + SECTOR]
    size, per_cluster, reserved, fats, entries, _, _, fat_size = struct.unpack_from('<HBHBHHBH', boot, 11)
    if image[510:512] != b'\x55\xAA' or size != SECTOR or b'FAT16' not in boot[54:62]:
        sys.exit('not an image with a FAT16 partition')
    fat = start + reserved * SECTOR
    root = fat + fats * fat_size * SECTOR
    first, cluster = root + entries * 32, per_cluster * SECTOR

    def chain(n):
        out = bytearray()
        while 2 <= n < 0xFFF8:
            at = first + (n - 2) * cluster
            out += image[at:at + cluster]
            n = struct.unpack_from('<H', image, fat + 2 * n)[0]
        return out

    def directory(raw):
        out = {}
        for i in range(0, len(raw), 32):
            e = raw[i:i + 32]
            if e[0] == 0:
                break
            if e[0] in (0xE5, 0x2E) or e[11] & 0x08:                # deleted, "." and "..", labels and long names
                continue
            when, day, n, length = struct.unpack_from('<HHHI', e, 22)
            if e[11] & 0x10:
                out[bytes(e[:11])] = directory(chain(n))
            else:
                f = out[bytes(e[:11])] = File(bytes(chain(n)[:length]), attributes=e[11])
                f.time, f.date = when, day
        return out
    return directory(image[root:first]), bytearray(image[:SECTOR]), bytearray(boot)


def name83(name):
    base, dot, extension = name.upper().rpartition('.') if '.' in name else (name.upper(), '', '')
    if not base or len(base) > 8 or len(extension) > 3 or not all(33 <= ord(c) < 127 and c not in '."*+,/:;<=>?[\\]|' for c in base + extension):
        return None
    return base.ljust(8).encode() + extension.ljust(3).encode()


def put(tree, path, file):
    """False if a name does not fit DOS."""
    names = [name83(p) for p in path]
    if None in names:
        return False
    for n in names[:-1]:
        tree = tree.setdefault(n, {})
    tree[names[-1]] = file
    return True


class Disk:
    def __init__(self):
        self.sectors = CYLINDERS * HEADS * TRACK - START
        clusters = self.sectors // PER_CLUSTER
        self.fat_size = (2 * (clusters + 2) + SECTOR - 1) // SECTOR
        self.clusters = (self.sectors - 1 - 2 * self.fat_size - ROOT_ENTRIES * 32 // SECTOR) // PER_CLUSTER
        assert 4085 <= self.clusters < 65525
        self.fat = [0xFFF8, 0xFFFF]
        self.data = bytearray()

    def store(self, data):
        """The first cluster of the data, stored in one piece; 0 for an empty file."""
        if not data:
            return 0
        size = PER_CLUSTER * SECTOR
        n, first = (len(data) + size - 1) // size, len(self.fat)
        if first + n > self.clusters + 2:
            sys.exit('the disk is full')
        self.fat += [*range(first + 1, first + n), 0xFFFF]
        self.data += data + bytes(n * size - len(data))
        return first

    @staticmethod
    def entry(name, attributes, cluster, length, when, day):
        return struct.pack('<11sB10xHHHI', name, attributes, when, day, cluster, length)

    def store_tree(self, tree, parent=None):
        """A directory: its place is taken before its content's, because the directories in it point back to it."""
        now = File(b'')
        size = PER_CLUSTER * SECTOR
        if parent is None:
            own = 0
        else:
            length = (len(tree) + 2) * 32
            own = self.store(bytes((length + size - 1) // size * size))
        out = bytearray()
        if parent is not None:
            out += self.entry(b'.          ', 0x10, own, 0, now.time, now.date)
            out += self.entry(b'..         ', 0x10, parent, 0, now.time, now.date)
        for name, x in tree.items():
            if isinstance(x, dict):
                out += self.entry(name, 0x10, self.store_tree(x, own), 0, now.time, now.date)
            else:
                out += self.entry(name, x.attributes, self.store(x.data), len(x.data), x.time, x.date)
        if parent is None:
            return out
        at = (own - 2) * size
        self.data[at:at + len(out)] = out
        return own

    def image(self, tree, mbr, boot):
        # the kernel first, then the shell: the boot sector finds the kernel in the root directory
        label = self.entry(b'LA486      ', 0x08, 0, 0, File(b'').time, File(b'').date)
        root = self.store_tree(tree) + label
        assert len(root) <= ROOT_ENTRIES * 32
        # the partition: type 6, active; first and last sector as cylinder, head, sector
        last = CYLINDERS - 1
        mbr[0x1BE:0x1FE] = struct.pack('<8BII', 0x80, 1, 1, 0, 6, HEADS - 1, TRACK | last >> 8 << 6, last & 255,
                                       START, self.sectors) + bytes(48)
        struct.pack_into('<HBHBHHBHHHII', boot, 11, SECTOR, PER_CLUSTER, 1, 2, ROOT_ENTRIES, 0, 0xF8, self.fat_size,
                         TRACK, HEADS, START, self.sectors)
        struct.pack_into('<BBBI11s8s', boot, 36, 0x80, 0, 0x29, int(time.time()) & 0xFFFFFFFF, b'LA486      ', b'FAT16   ')
        fat = struct.pack(f'<{len(self.fat)}H', *self.fat).ljust(self.fat_size * SECTOR, b'\0')
        return bytes(mbr) + bytes((START - 1) * SECTOR) + bytes(boot) + fat * 2 + root.ljust(ROOT_ENTRIES * 32, b'\0') + bytes(self.data)


def main():
    a = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    a.add_argument('--bare', action='store_true')
    a.add_argument('freedos')
    a.add_argument('card')
    a.add_argument('more', nargs='*')
    a = a.parse_args()
    source, mbr, boot = read_fat16(open(a.freedos, 'rb').read())
    kernel, shell, dos = (name83(n) for n in ('KERNEL.SYS', 'COMMAND.COM', 'FREEDOS'))
    if any(n not in source for n in (kernel, shell, dos)):
        sys.exit('no FreeDOS in ' + a.freedos)
    tree = {n: source[n] for n in (kernel, shell, dos)}
    if a.bare:
        tree[dos] = {name83('BIN'): {shell: source[dos][name83('BIN')][shell]}}
    tree[name83('FDCONFIG.SYS')] = File(CONFIG.replace('\n', '\r\n').encode())
    tree[name83('FDAUTO.BAT')] = File(STARTUP.replace('\n', '\r\n').encode())
    tree[name83('TEMP')] = {}
    tree[name83('GAMES')] = {}
    places = {'GAMES': ['GAMES'], 'SOUND': ['SOUND'], 'BIN': ['FREEDOS', 'BIN']}
    for g in a.more:
        skipped = []
        title, equals, folder = g.partition('=')
        if os.path.isdir(g) or equals and os.path.isdir(folder):
            top = [title] if equals and not os.path.isdir(g) else ['GAMES', os.path.basename(os.path.abspath(g))]
            g = g if os.path.isdir(g) else folder
            for folder, _, names in os.walk(g):
                inside = os.path.relpath(folder, g).split(os.sep) if folder != g else []
                for n in names:
                    p = os.path.join(folder, n)
                    if not put(tree, [*top, *inside, n], File(open(p, 'rb').read(), time.localtime(os.path.getmtime(p))[:6])):
                        skipped.append(n)
        elif zipfile.is_zipfile(g):
            with zipfile.ZipFile(g) as z:
                found = 0
                for i in z.infolist():
                    p = [x for x in i.filename.replace('\\', '/').split('/') if x]
                    if i.is_dir() or p[0].upper() not in places or len(p) < 2 or p[-1].lower().endswith('.doc'):
                        continue
                    found += 1
                    if not put(tree, [*places[p[0].upper()], *p[1:]], File(z.read(i), i.date_time)):
                        skipped.append(i.filename)
                if not found:
                    sys.exit(f'{g}: no GAMES, SOUND or BIN folder in it')
        else:
            n = os.path.basename(g)
            if not put(tree, ['FREEDOS', 'BIN', n], File(open(g, 'rb').read(), time.localtime(os.path.getmtime(g))[:6])):
                skipped.append(n)
        print(f'{os.path.basename(g)}' + (f': left out, not DOS names: {", ".join(skipped)}' if skipped else ''))
    tools = tree[dos][name83('BIN')]
    if name83('DOS32A.EXE') in tools:
        tools.setdefault(name83('DOS4GW.EXE'), tools[name83('DOS32A.EXE')])

    ours = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', 'build', 'dos')
    for n, where in (('RECV.COM', []), ('NOVESA.COM', ['FREEDOS', 'BIN']), ('USBLOG.COM', ['FREEDOS', 'BIN']),
                     ('KEYMOUSE.COM', ['FREEDOS', 'BIN']), ('SHOT.COM', ['FREEDOS', 'BIN']), ('BLE.COM', ['FREEDOS', 'BIN'])):
        if os.path.exists(os.path.join(ours, n)):
            put(tree, [*where, n], File(open(os.path.join(ours, n), 'rb').read()))
        else:
            print(f'without {n}: dos/build.sh makes it')

    def there(path):
        x = tree
        for n in path.split('\\'):
            x = x.get(name83(n)) if isinstance(x, dict) else None
        return x is not None
    for n, f in start_files(there).items():
        put(tree, ['BAT', n], f)
    disk = Disk()
    data = disk.image(tree, mbr, boot)
    with open(a.card, 'wb') as f:
        f.write(data)
    print(f'{a.card}: {len(data) / 1e6:.1f} MB to write; a disk of {CYLINDERS * HEADS * TRACK * SECTOR / 1e6:.0f} MB ({CYLINDERS},{HEADS},{TRACK}), '
          f'{(disk.clusters + 2 - len(disk.fat)) * PER_CLUSTER * SECTOR / 1e6:.0f} MB free')


if __name__ == '__main__':
    main()
