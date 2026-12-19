#!/bin/zsh
# Flipper (Unleashed) IR kod cozuculerini indirip Mac icin ham_coz'u derler.
set -e
cd ${0:A:h}
if [[ ! -d lib/infrared/encoder_decoder ]]; then
  gh api 'repos/DarkFlippers/unleashed-firmware/git/trees/dev?recursive=1' --jq '.tree[] | select(.type=="blob") | .path' \
    | grep '^lib/infrared/encoder_decoder/' | while read f; do
      mkdir -p "$(dirname $f)"
      gh api "repos/DarkFlippers/unleashed-firmware/contents/$f?ref=dev" --jq .content | base64 -d > "$f"
    done
fi
cc -O2 -w -Ishim -Ilib/infrared/encoder_decoder -o ham_coz ham_coz.c $(find lib -name '*.c')
echo "derlendi: $(pwd)/ham_coz"
