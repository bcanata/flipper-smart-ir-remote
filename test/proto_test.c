/* uir_proto: rastgele bolunmus akis, cop bayt, bozuk CRC ve sinir uzunluklariyla sinama */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include "uir_proto.h"
int main(void) {
    srand(1234);
    static uint8_t akis[200000]; size_t n = 0; int beklenen = 0, hata = 0;
    UirCerceve gonderilen[400];
    for(int i = 0; i < 400; i++) {
        if(rand() % 5 == 0) for(int j = rand() % 20; j; j--) akis[n++] = (uint8_t)rand(); /* cop */
        UirCerceve* f = &gonderilen[beklenen];
        f->tur = (uint8_t)rand(); f->id = (uint8_t)i;
        f->uzunluk = (i % 50 == 0) ? UIR_PROTO_YUK_MAX : (uint16_t)(rand() % 300);
        for(int j = 0; j < f->uzunluk; j++) f->yuk[j] = (uint8_t)rand();
        size_t k = uir_cerceve_kodla(f->tur, f->id, f->yuk, f->uzunluk, akis + n);
        if(rand() % 17 == 0) { akis[n + k - 1] ^= 0x5A; n += k; continue; } /* bozuk CRC: atlanmali */
        n += k; beklenen++;
    }
    UirCozucu c; uir_cozucu_sifirla(&c); c.atilan = 0;
    UirCerceve f; int alinan = 0;
    for(size_t i = 0; i < n;) {
        size_t parca = 1 + rand() % 243; /* BLE yazma boyu */
        for(size_t j = 0; j < parca && i < n; j++, i++)
            if(uir_cozucu_bayt(&c, akis[i], &f)) {
                UirCerceve* g = &gonderilen[alinan];
                if(alinan >= beklenen || f.tur != g->tur || f.id != g->id || f.uzunluk != g->uzunluk ||
                   memcmp(f.yuk, g->yuk, f.uzunluk)) { if(hata < 5) printf("uyusmaz %d\n", alinan); hata++; }
                alinan++;
            }
    }
    uint8_t buyuk[1000]; if(uir_cerceve_kodla(1, 1, buyuk, UIR_PROTO_YUK_MAX + 1, buyuk) != 0) hata++;
    printf("gonderilen %d, alinan %d, atilan bayt %u, hata %d\n", beklenen, alinan, c.atilan, hata);
    return hata || alinan != beklenen;
}
