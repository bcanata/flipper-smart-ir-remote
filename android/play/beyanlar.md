# Play Console yanıt taslağı

Konsoldaki soru metinleri değişebilir; göndermeden önce her yanıt ekrandaki soruyla karşılaştırılır.

| Alan | Yanıt |
|---|---|
| Uygulama adı | Smart IR Remote |
| Paket | `dev.canata.smartir` |
| Tür / kategori | Uygulama / Araçlar (Tools) |
| Ücret | Ücretsiz |
| Gizlilik politikası | https://smartir.canata.dev/privacy |
| Web sitesi | https://smartir.canata.dev |
| Reklam | Yok |
| Uygulama erişimi | Tüm işlevler oturum açmadan kullanılır. Not: verici ya da Flipper yoksa Ayarlar'dan Demo modu açılır. |
| Hedef kitle | 13 yaş ve üstü (çocuklara yönelik değil) |
| Haber / sağlık / finans / devlet uygulaması | Hayır |
| Reklam kimliği | Kullanılmıyor (`AD_ID` izni yok) |

## Veri güvenliği

- Kullanıcı verisi topluyor ya da paylaşıyor mu: **Hayır**. Uygulamanın `INTERNET` izni yoktur; favoriler ve ayarlar
  cihazda kalır, Bluetooth yalnız kullanıcının kendi Flipper'ı ile konuşur.

## İçerik derecelendirme

- Şiddet, cinsellik, küfür, uyuşturucu, kumar: Hayır
- Kullanıcılar arası iletişim, içerik paylaşımı, konum paylaşımı: Hayır
- Dijital satın alma: Hayır

## İzinler

| İzin | Gerekçe |
|---|---|
| `TRANSMIT_IR` | Kodları telefonun vericisiyle göndermek |
| `BLUETOOTH_SCAN` (`neverForLocation`), `BLUETOOTH_CONNECT` | Flipper'ı bulup bağlanmak |
| Konum (yalnız Android 11 ve öncesi, `maxSdkVersion=30`) | Bu sürümlerde BLE taraması için sistem şartı; konum okunmaz |
