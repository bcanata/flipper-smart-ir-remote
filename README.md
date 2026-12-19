# Flipper Smart IR Remote (Akıllı IR Kumanda)

[![Build](https://github.com/bcanata/flipper-smart-ir-remote/actions/workflows/build.yml/badge.svg)](https://github.com/bcanata/flipper-smart-ir-remote/actions/workflows/build.yml)

A universal TV remote for Flipper Zero that works on **code families** (protocol + address)
instead of blindly firing a list of Power codes. Once one code hits, it opens **every button**
of that TV's remote and saves it as a normal `.ir` file you can use in the stock Infrared app.

*Türkçe açıklama aşağıda.*

| Menu | Test key | Scanning | Paused on a hit |
|---|---|---|---|
| ![](docs/en/menu.png) | ![](docs/en/secim.png) | ![](docs/en/tarama_calisiyor.png) | ![](docs/en/tarama.png) |

| Full remote | Command explorer | Identify | Saved file in the stock Infrared app |
|---|---|---|---|
| ![](docs/en/kumanda.png) | ![](docs/en/gezgin.png) | ![](docs/en/tani.png) | ![](docs/kaydedilen_kumanda.png) |

## Features

- **Scan** with a non-toggling test key (Vol+ or Mute when the TV is on, Power when it is off).
  Pause with OK, step back/forward one code at a time with Left/Right (reaction lag won't make you
  miss the hit), resend with Up, resume with Down. Press **OK ("Bu!")** on the code that worked to
  open the whole remote.
- **Identify**: point any working remote at the Flipper and press a key; the family is decoded
  and looked up directly, no scanning needed.
- **Brand list**: pick a code set manually.
- **Save** the found remote to `/ext/infrared/<name>.ir` (parsed and raw signals).
- **Command explorer**: step through every command of the found address to discover buttons
  missing from the database, and add them to the remote.
- **Raw-only remotes are not lost**: captures that Flipper cannot decode are kept as raw sets,
  grouped by protocol + address where the protocol could be identified, and scanned last.
- **English and Turkish UI** — switch with *Language* in the main menu; the choice is remembered
  (`/ext/apps_data/uni_ir/dil`). English is the default.
- Encoders for protocols Flipper has no encoder for (**JVC, Sharp, Denon, Mitsubishi, Thomson**),
  so the explorer works on those families too. Definitions follow
  [IrpTransmogrifier](https://github.com/bengtmartensson/IrpTransmogrifier)'s `IrpProtocols.xml`; on
  730 of 738 real captures the encoder output decodes to identical bits (both frames).

## Database (`files/tv.uir`)

Built offline by `tools/db_uret.py` from [Flipper-IRDB](https://github.com/Lucaslhm/Flipper-IRDB)
TV files plus the firmware's own `tv.ir`:

1. Parsed signals are grouped into families `(protocol, address)`; families that co-occur in the
   same remote files (e.g. Sony SIRC/SIRC15, Panasonic Kaseikyo) are merged into one code set.
2. Button names are normalised to a canonical set and chosen by majority vote per command.
3. Raw captures are first run through **Flipper's own decoders compiled for the host**
   (`tools/ham_coz`), so they decode exactly as on the device (~57%).
4. The rest are analysed by `tools/protokol_bul.py`: NEC-like frames with non-standard headers,
   time-scaled Sony captures, mark-stretched RC5 (e.g. Grundig), JVC, Sharp/Denon, Mitsubishi,
   Thomson, Proton, Konka and generic pulse-distance/biphase structures.
5. Families common in Turkey (Vestel, Arçelik/Grundig, Samsung, LG …) are scanned first.

Current build: 244 code sets, 275 families (176 scannable), 6,981 commands, 53 raw sets (537 raw signals).
The generator is deterministic (`PYTHONHASHSEED=0`), so the same sources give a byte-identical `tv.uir`.

Regenerate:

```bash
tools/veritabani_uret.sh
```

## Build & install

```bash
ufbt                 # build -> dist/uni_ir.fap
ufbt launch          # install & run on a connected Flipper
```

Developed and tested on **Unleashed** firmware (`unlshd-097`); CI builds it against both the Unleashed and the official release SDK. The app has been exercised on a real
Flipper (scan, identify screen, brand list, save, explorer), but the codes have **not yet been
verified against many real TVs** — reports are welcome.

## Sources & licenses

| Source | License | Used for |
|---|---|---|
| [Lucaslhm/Flipper-IRDB](https://github.com/Lucaslhm/Flipper-IRDB) (submodule `tools/irdb`) | CC0-1.0 | IR signal database |
| [DarkFlippers/unleashed-firmware](https://github.com/DarkFlippers/unleashed-firmware) | GPL-3.0 | `tv.ir` universal remote data; `lib/infrared/encoder_decoder` copied into `tools/ham_coz/lib` |
| [flipperdevices/flipperzero-firmware](https://github.com/flipperdevices/flipperzero-firmware) / ufbt SDK | GPL-3.0 | App SDK |
| [bengtmartensson/IrpTransmogrifier](https://github.com/bengtmartensson/IrpTransmogrifier) | GPL-3.0 | Protocol timing definitions (IRP notation, referenced in `uir_kod.h`) — no code copied |

This project is licensed under **GPL-3.0** (see [LICENSE](LICENSE)).

---

## Türkçe

Flipper Zero için **kod ailesi** (protokol + adres) mantığıyla çalışan evrensel TV kumandası.
Bir kod tuttuğunda o TV'nin **bütün tuşlarını** açar ve Flipper'ın kendi Infrared uygulamasında
kullanılabilen bir `.ir` dosyası olarak kaydeder.

- **Tara:** Önce deneme tuşu seçilir: Ses+ / Mute (TV açıkken) ya da Power (TV kapalıyken).
  OK ile durdur, Sol/Sağ ile tek tek geri-ileri git, Yukarı ile tekrar gönder, Aşağı ile devam et;
  tutan kodda **OK ("Bu!")**.
- **Tanı:** Çalışan bir kumandanın tuşuna bas; aile doğrudan bulunur.
- **Marka listesi:** Kod setini elle seç.
- **Kaydet:** `/ext/infrared/<ad>.ir`.
- **Komut gezgini:** Bulunan adreste veritabanında olmayan komutları dene ve kumandaya ekle.
- Flipper'ın çözemediği ham kayıtlar da kullanılır; Türkiye'de yaygın markalar (Vestel,
  Arçelik/Grundig, Samsung, LG) önce denenir.

Arayüz **Türkçe ve İngilizce**dir; ana menüdeki *Dil* öğesiyle değiştirilir ve seçim hatırlanır
(varsayılan İngilizce). Flipper fontunda Türkçe karakter olmadığı için Türkçe metinler ASCII'dir.

| Menü | Deneme tuşu | Tarama (durdu) | Kumanda | Komut gezgini |
|---|---|---|---|---|
| ![](docs/menu.png) | ![](docs/secim.png) | ![](docs/tarama.png) | ![](docs/kumanda.png) | ![](docs/gezgin.png) |
