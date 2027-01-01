#!/usr/bin/env python3
"""Stage the DOS tools for send.py, or just Allegro for the cross compiler."""
import argparse
import hashlib
import subprocess
import zipfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
CACHE = ROOT / 'third_party/djgpp'
BUILD = ROOT / 'build/gamedev'

# Select the compiler, headers, libraries, manuals and IDE for an 8.3 disk.
ALLEGRO = ('v2tk/allegro/all422ar2', 'bbb1c63f3475607c78cc6ef4c9494e1e2f0bd2b8a6825d6ea11d3b5888ac38eb',
           ('include/', 'lib/liballeg.a', 'info/allegro.info'))
PACKAGES = [
    ('v2/djdev205', '4557dfb6c161d326680ae5fa71f0098ac49425a1b11b90a020b83162eb705dda',
     ('djgpp.env', 'bin/', 'include/', 'lib/', 'tmp/', 'copying', 'info/')),
    ('v2gnu/gcc346b', '05a85a3166a5f96cfd3bfe10c3515e28b1382f776727d30b6060dc8e8210bb2b',
     ('bin/gcc.exe', 'bin/cpp.exe', 'lib/', 'libexec/', 'info/gcc.info', 'info/cpp.info', 'gnu/gcc-3.46/copying')),
    ('v2gnu/gpp346b', '68cad40c49cbb2e1f2fef06bc26ffeddf159c67325e736ea604a95c82c832042',
     ('bin/', 'include/', 'lib/', 'libexec/')),
    ('v2gnu/bnu2351b', 'caa2160831563ec743eb73cf97f745e3fe871d91284c0170e38091b872cea32f',
     ('bin/as.', 'bin/ld.', 'bin/ar.', 'bin/nm.', 'bin/strip.', 'bin/objdump.', 'bin/ranlib.', 'lib/')),
    ('v2gnu/mak44b', 'a8af3ebd320ec39beded4b8762aae2ab82c4e8db44a0a8721f98afe89801c3af',
     ('bin/', 'share/info/')),
    ('v2apps/rhid15ab', '7a8fbdfc814692e5bd000e6947a9325872fe77a13c8c0ea4da8b9b4107c6b359',
     ('bin/rhide.exe', 'share/rhide/', 'share/info/', 'share/doc/rhide/')),
    ALLEGRO,
]


def fetch(package, digest):
    archive = CACHE / (Path(package).name + '.zip')
    if not archive.exists():
        CACHE.mkdir(parents=True, exist_ok=True)
        temp = archive.with_suffix('.part')
        url = f'https://www.delorie.com/pub/djgpp/current/{package}.zip'
        subprocess.run(['curl', '-fsSL', '--retry', '2', url, '-o', temp], check=True)
        if hashlib.sha256(temp.read_bytes()).hexdigest() != digest:
            raise SystemExit(f'Checksum mismatch: {temp}')
        temp.replace(archive)
    elif hashlib.sha256(archive.read_bytes()).hexdigest() != digest:
        raise SystemExit(f'Checksum mismatch: {archive}')
    return archive


def short_name(part):
    # DOS truncates long #include names. send.py would add ~1 instead.
    name, _, ext = part.partition('.')
    return (name[:8] + ('.' + ext[:3] if ext else '')).upper()


def stage(native):
    dest = BUILD / ('DJGPP' if native else 'allegro')
    seen = set()
    for package, digest, prefixes in PACKAGES if native else [ALLEGRO]:
        with zipfile.ZipFile(fetch(package, digest)) as archive:
            for name in archive.namelist():
                if name.endswith('/') or not name.startswith(prefixes) or '/install-tools/' in name:
                    continue
                path = Path(name)
                if native:
                    path = Path(*(short_name(part) for part in path.parts))
                if path in seen:
                    raise SystemExit(f'Duplicate file: {path}')
                seen.add(path)
                out = dest / path
                out.parent.mkdir(parents=True, exist_ok=True)
                out.write_bytes(archive.read(name))
    if native:
        for name in ('gamedev.bat', 'makefile', 'rhide.env', 'orbit.c', 'flat.cpp'):
            folder = BUILD / ('BAT' if name.endswith('.bat') else 'CODE')
            folder.mkdir(exist_ok=True)
            data = Path(__file__).with_name(name).read_text()
            (folder / name.upper()).write_bytes(data.replace('\n', '\r\n').encode('ascii'))
    print(f'{len(seen)} files in {dest}')


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--native', action='store_true', help='prepare the on-board tools')
    stage(parser.parse_args().native)
