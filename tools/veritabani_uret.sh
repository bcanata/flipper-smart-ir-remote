#!/bin/zsh
# files/tv.uir veritabanini kaynaklardan yeniden uretir.
#   1) Flipper-IRDB (CC0-1.0)      -> tools/irdb (git submodule)
#   2) Unleashed tv.ir (GPL-3.0)   -> indirilir
#   3) Flipper IR kod cozuculeri   -> tools/ham_coz (Unleashed lib/infrared, GPL-3.0)
set -e
cd ${0:A:h}
git -C .. submodule update --init --depth 1 tools/irdb
[[ -x ham_coz/ham_coz ]] || ./ham_coz/derle.sh
mkdir -p .cache
curl -fsSL -o .cache/tv.ir \
  https://raw.githubusercontent.com/DarkFlippers/unleashed-firmware/dev/applications/main/infrared/resources/infrared/assets/tv.ir
python3 db_uret.py irdb .cache/tv.ir
