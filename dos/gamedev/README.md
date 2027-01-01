# Write DOS games for la486

| ![Orbit in RHIDE](../../docs/images/rhide.png) | ![Orbit in VGA](../../docs/images/orbit.png) |
| :---: | :---: |
| Editing on the ULX3S | Playing on the same board |

Use [DJGPP](https://www.delorie.com/djgpp/zip-picker.html) for 32-bit protected mode and
[Allegro 4.2.2](https://www.delorie.com/pub/djgpp/current/v2tk/allegro/) for graphics and input.
Both ways of building use the same Allegro headers and static library. The board needs FreeDOS with
`CWSDPMI.EXE` on the PATH, as on the release card. Keep the usual HIMEMX setup. Neither EMS nor a long filename driver is needed.

## Build on the host

At the repository root, with the board at the DOS prompt on `/dev/ttyUSB0`, run

```sh
dos/gamedev/cross.sh --run
```

This builds [Orbit](orbit.c), copies it to `C:\CODE\HOST\ORBIT.EXE` and starts it. Move with the arrows,
collect the gold stars and press Esc to quit. Each run replaces only the matching executable in
`C:\CODE\HOST`. Your DOS sources and native builds in `C:\CODE` are separate.
The program inherits the current DOS working directory. Copy any data files it needs there.

```sh
dos/gamedev/cross.sh dos/gamedev/orbit.c                  # build/gamedev/orbit.exe, no board needed
dos/gamedev/cross.sh --run dos/gamedev/flat.cpp           # C++ flat memory test
dos/gamedev/cross.sh --run mygame.cpp -std=gnu++17        # your own file
```

Use a stem of up to eight letters, digits or underscores for upload. The first source sets the output name
and selects GCC for `.c` (including DOS `.C`) or G++ for `.cpp`. Extra arguments go to the compiler.
The wrapper passes `-march=i486 -O2 -s -lalleg -lemu` and uses GNU inline semantics for Allegro's C headers.
The board has no x87. Prefer integer or fixed-point arithmetic in the game loop.

You need Bash, Python 3 and curl. The wrapper looks for `i586-pc-msdosdjgpp-gcc` or `i586-pc-msdosdjgpp-g++`
on the PATH and then in `.tools/djgpp/bin`. On x86-64 Linux it can fetch and unpack
[build-djgpp GCC 12.2.0](https://github.com/andrewwutw/build-djgpp/releases/tag/v3.4)
there with `sha256sum`, tar and bzip2. Other hosts need a DJGPP cross-compiler on the PATH.
The USB commands use the repository's Linux serial tools. Building on the host needs no compiler on the card.

## Build on the board

Type `gamedev` after boot. This sets up the current shell and changes to `C:\CODE`.
It leaves `FDAUTO.BAT` and `FDCONFIG.SYS` alone.

```bat
gamedev
make
orbit
make flat.exe
flat
rhide orbit.c
```

[RHIDE](https://www.delorie.com/pub/djgpp/current/v2apps/) is a text-mode IDE.
The local [rhide.env](rhide.env) supplies the 486 and Allegro options.
Use F2 to save, Ctrl-F9 to build and run, and Alt-X to quit. For a standalone build at the prompt use

```bat
gcc -march=i486 -s orbit.c -o orbit.exe -lalleg -lemu
gpp -march=i486 -s flat.cpp -o flat.exe -lemu
```

The native tools are DJGPP 2.05, GCC and G++ 3.4.6, binutils 2.35.1, GNU Make 4.4 and RHIDE 1.5.
On the 50 MHz board, a clean build took about 45 seconds for Orbit and 50 seconds for Flat. Use C++98 for shared sources.
Build newer C++ on the host. Recompile from source when switching compilers, particularly for C++.
The [flat test](flat.cpp) writes and reads 65,537 unsigned integers in one vector.

## Install on another card

Allow 37 MiB for the tools plus space for temporary files, programs and DPMI swap.
From the repository root, with FreeDOS at its prompt, use

```sh
dos/gamedev/setup.py --native
tools/send.py --quit build/gamedev/{DJGPP,CODE,BAT} 'C:\'
```

This is a fresh install. The upload stops at an existing file. Back up any work in `C:\CODE`
before replacing examples. The installer checks the downloads against pinned SHA-256 sums and
stages DOS short names, including the truncated names GCC expects for C++ headers.

For a new personal [card image](../../docs/development.md#make-an-sd-card), run the same setup
and add the following arguments to `python3 tools/make_card.py` along with CWSDPMI.

```sh
DJGPP=build/gamedev/DJGPP CODE=build/gamedev/CODE BAT=build/gamedev/BAT
```
