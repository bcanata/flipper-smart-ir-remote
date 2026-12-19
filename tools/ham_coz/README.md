# ham_coz

Host (macOS/Linux) build of the Flipper Zero infrared decoders, used by
`tools/db_uret.py` to decode raw IR captures exactly like the device does.

`lib/infrared/encoder_decoder/` is copied unchanged from
[DarkFlippers/unleashed-firmware](https://github.com/DarkFlippers/unleashed-firmware)
(`lib/infrared/encoder_decoder`, branch `dev`), licensed under **GPL-3.0**.
`shim/` replaces the few Flipper core macros (`furi_assert`, `furi_check`, ...) so it compiles on a PC.

Build: `./derle.sh` (downloads the sources with `gh` if `lib/` is missing).
