#!/bin/zsh
# files/<kategori>.uir veritabanlarini kaynaklardan yeniden uretir.
#   1) Flipper-IRDB (CC0-1.0)                      -> tools/irdb (git submodule)
#   2) Unleashed tv.ir / audio.ir / projectors.ir  -> indirilir (GPL-3.0)
#   3) Flipper IR kod cozuculeri                    -> tools/ham_coz (Unleashed lib/infrared, GPL-3.0)
set -e
cd ${0:A:h}
git -C .. submodule update --init --depth 1 tools/irdb
[[ -x ham_coz/ham_coz ]] || ./ham_coz/derle.sh
mkdir -p .cache
for f in tv audio projectors; do
  curl -fsSL -o .cache/$f.ir \
    https://raw.githubusercontent.com/DarkFlippers/unleashed-firmware/dev/applications/main/infrared/resources/infrared/assets/$f.ir
done
python3 db_uret.py --kategori=tv          irdb .cache/tv.ir
python3 db_uret.py --kategori=ses         irdb .cache/audio.ir
python3 db_uret.py --kategori=projeksiyon irdb .cache/projectors.ir
python3 db_uret.py --kategori=uydu        irdb
python3 db_uret.py --kategori=isitici     irdb  # isitici, somine, vantilator
# iPhone uygulamasi (App Store) yalniz CC0 veriyle paketlenir; genisletilmis
# veritabani kullanicinin kendi Flipper'indan Bluetooth ile indirilir.
for k in tv ses projeksiyon uydu isitici; do
  python3 db_uret.py --kategori=$k --cikti=../apple/SmartIRApp/Databases irdb
done
