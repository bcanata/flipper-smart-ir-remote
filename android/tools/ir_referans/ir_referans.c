/* Android'deki Kotlin IR kodlayicisinin birim testleri icin referans ureticisi.
 * Sureleri Flipper'in kendi kodlayicisi (tools/ham_coz/lib) uretir; tekrar sayisi
 * infrared_send() ile aynidir: infrared_get_protocol_min_repeat_count().
 *
 * Cikti (kanonik bicim: isikla baslar, ayni seviyedeki komsu sureler birlesik,
 * bastaki ve sondaki bosluk atilmis):
 *   aile <dosya> <aile no> <protokol> <adres> <komut sayisi> <crc32>
 *     crc32: ailenin butun komutlari icin sirayla u32 n + n x u32 sure
 *   ornek <protokol> <adres> <komut> <toggle> <frekans> <sure>... */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include "infrared.h"
#include "uir_db.h"
#include "uir_proto.h"

#define MAX 4096

static bool oku(void* ctx, uint32_t off, void* buf, size_t len) {
    return fseek(ctx, off, SEEK_SET) == 0 && fread(buf, 1, len, ctx) == len;
}

/* toggle=1: ayni kodlayici ikinci kez sifirlanir (RC5/RC6 toggle biti degisir) */
static uint32_t kodla(InfraredProtocol p, uint32_t adr, uint32_t kmt, int toggle, uint32_t* out) {
    InfraredMessage m = {.protocol = p, .address = adr, .command = kmt, .repeat = false};
    InfraredEncoderHandler* h = infrared_alloc_encoder();
    infrared_reset_encoder(h, &m);
    if(toggle) infrared_reset_encoder(h, &m);
    int kalan = (int)infrared_get_protocol_min_repeat_count(p);
    uint32_t n = 0;
    bool son = false; /* son yazilanin seviyesi */
    while(kalan > 0) {
        uint32_t sure;
        bool seviye;
        if(infrared_encode(h, &sure, &seviye) == InfraredStatusDone) kalan--;
        if(n == 0 && !seviye) continue;
        if(n && seviye == son) {
            out[n - 1] += sure;
        } else {
            if(n >= MAX) abort();
            out[n++] = sure;
            son = seviye;
        }
    }
    if(n && !son) n--;
    infrared_free_encoder(h);
    return n;
}

static void ornek(InfraredProtocol p, uint32_t adr, uint32_t kmt, int toggle) {
    uint32_t t[MAX];
    uint32_t n = kodla(p, adr, kmt, toggle, t);
    printf("ornek %s %X %X %d %u", infrared_get_protocol_name(p), adr, kmt, toggle,
           infrared_get_protocol_frequency(p));
    for(uint32_t i = 0; i < n; i++) printf(" %u", t[i]);
    printf("\n");
}

int main(int argc, char** argv) {
    for(int p = 0; p < InfraredProtocolMAX; p++) {
        ornek(p, 0x01, 0x0C, 0);
        ornek(p, 0x02, 0x55, 0);
        ornek(p, 0x3A5C7E1F, 0xA5C396F0, 0); /* fazla bitler Flipper gibi atilmali */
        ornek(p, 0x01, 0x0C, 1);
    }
    for(int a = 1; a < argc; a++) {
        FILE* f = fopen(argv[a], "rb");
        UirDb db;
        if(!f || !uir_db_ac(&db, oku, f)) return 1;
        const char* ad = strrchr(argv[a], '/');
        ad = ad ? ad + 1 : argv[a];
        for(int i = 0; i < db.h.n_fam; i++) {
            const UirFam* fm = &db.fam[i];
            InfraredProtocol p = infrared_get_protocol_by_name(db.proto[fm->proto]);
            UirCmd* c = malloc(sizeof(UirCmd) * fm->cmd_count);
            uint16_t say = uir_db_komutlar(&db, fm, c, fm->cmd_count);
            uint32_t crc = 0, t[MAX + 1];
            for(uint16_t j = 0; j < say; j++) {
                t[0] = kodla(p, fm->address, c[j].command, 0, t + 1);
                crc = uir_crc32(crc, (uint8_t*)t, (t[0] + 1) * 4);
            }
            printf("aile %s %d %s %X %u %08X\n", ad, i, db.proto[fm->proto], fm->address, say, crc);
            free(c);
        }
        uir_db_kapat(&db);
        fclose(f);
    }
    return 0;
}
