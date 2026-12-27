#!/bin/zsh
# Kotlin kodlayici testlerinin referansini Flipper'in C kodlayicisindan uretir.
set -e
cd ${0:A:h}/../../..
D=$(mktemp -d)
L=tools/ham_coz/lib/infrared/encoder_decoder
cc -O1 -w -I. -Itools/ham_coz/shim -I$L -o $D/ref android/tools/ir_referans/ir_referans.c \
  uir_db.c uir_proto.c $(find $L -name '*.c')
$D/ref apple/SmartIRApp/Databases/{tv,ses,projeksiyon,uydu,isitici}.uir > android/app/src/test/resources/flipper_referans.txt
rm -r $D
wc -l android/app/src/test/resources/flipper_referans.txt
