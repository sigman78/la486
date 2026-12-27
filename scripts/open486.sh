#!/bin/bash
# open486 as we build it: upstream at the pinned commit plus patches/*.patch -> build/open486, a git clone with one
# commit a patch.
#   open486.sh          make it (an existing one is kept if it has the same patches)
#   open486.sh save     write its commits back to patches/ (after changing and committing something there)
set -e
cd "$(dirname "$0")/.."; ROOT=$PWD; W=build/open486
PIN=$(awk '$3 == "open486_fpga" { print $4 }' scripts/fetch_upstream.sh | tail -1)
[ -d third_party/open486_fpga ] || scripts/fetch_upstream.sh
G=(git -c user.name=la486 -c user.email=la486@localhost -c core.autocrlf=false)
if [ "$1" = save ]; then
  [ -z "$(git -C $W status --porcelain --untracked-files=no)" ] || { echo "$W has changes that are not committed"; exit 1; }
  rm -f patches/*.patch; git -C $W format-patch -q -N --zero-commit --no-signature -o $ROOT/patches $PIN; ls patches
  echo "$(cat patches/*.patch | sha256sum | cut -c1-16)-$PIN" > $W/.git/la486; exit
fi
STAMP=$(cat patches/*.patch 2>/dev/null | sha256sum | cut -c1-16)-$PIN
[ "$(cat $W/.git/la486 2>/dev/null)" = "$STAMP" ] && exit
if [ -d $W ]; then
  # work that is only here must not be lost
  [ -z "$(git -C $W status --porcelain --untracked-files=no)" ] || { echo "$W has changes that are not committed: 'save' or drop them"; exit 1; }
  mv $W $W.old.$(date +%s)
fi
git clone -q --no-hardlinks third_party/open486_fpga $W; git -C $W checkout -q -B la486 $PIN
shopt -s nullglob; P=(patches/*.patch); [ ${#P[@]} = 0 ] || "${G[@]}" -C $W am -q "${P[@]/#/$ROOT/}"
echo $STAMP > $W/.git/la486; echo "$W: $PIN + ${#P[@]} patches"
