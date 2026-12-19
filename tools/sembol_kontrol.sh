#!/bin/zsh
# Derlenen .fap'in firmware'de disa acik olmayan sembol kullanip kullanmadigini kontrol eder
# (cihazda "MissingImports" hatasini derlemede yakalar).
NM=$(find ~/.ufbt/toolchain -name 'arm-none-eabi-nm' | head -1)
API=~/.ufbt/current/sdk_headers/f7_sdk/targets/f7/api_symbols.csv
eksik=$(comm -23 <($NM -u ${1:-$HOME/.ufbt/build/uni_ir.fap} | awk '{print $2}' | sort -u) \
                 <(awk -F, '$2=="+" && ($1=="Function"||$1=="Variable"){print $3}' $API | sort -u))
[[ -z $eksik ]] && echo "semboller tamam" || { echo "firmware'de olmayan semboller:"; echo $eksik; exit 1; }
