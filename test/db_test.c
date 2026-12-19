/* Mac'te uir_db okuyucusunu sinar: cc -I.. db_test.c ../uir_db.c */
#include <stdio.h>
#include <string.h>
#include <stdlib.h>
#include <strings.h>
#include <ctype.h>
#include "uir_db.h"
static bool oku(void* ctx, uint32_t off, void* buf, size_t len) {
    FILE* f = ctx; return fseek(f, off, SEEK_SET) == 0 && fread(buf, 1, len, f) == len;
}
int main(int argc, char** argv) {
    FILE* f = fopen(argc > 1 ? argv[1] : "../files/tv.uir", "rb");
    UirDb db; if(!f || !uir_db_ac(&db, oku, f)) { puts("ACILAMADI"); return 1; }
    printf("set %u aile %u komut %u proto %u ad %u\n", db.h.n_set, db.h.n_fam, db.h.n_cmd, db.h.n_proto, db.h.n_name);
    int hata = 0, testli = 0;
    UirCmd c[512];
    for(int i = 0; i < db.h.n_fam; i++) {
        UirFam* fm = &db.fam[i];
        uint16_t n = uir_db_komutlar(&db, fm, c, 512);
        if(n != fm->cmd_count) { printf("aile %d: %u/%u\n", i, n, fm->cmd_count); hata++; }
        if(fm->test_mask) testli++;
        for(int t = 0; t < 3; t++) if(fm->test_mask & (1 << t)) {
            int var = 0; for(int j = 0; j < n; j++) if(c[j].command == fm->test_cmd[t]) var = 1;
            if(!var) { printf("aile %d test %d yok\n", i, t); hata++; }
        }
    }
    int lg = uir_db_aile_bul(&db, "NEC", 0x04), ves = uir_db_aile_bul(&db, "RC5", 0x01);
    UirSet s1, s2; uir_db_set(&db, db.fam[lg < 0 ? 0 : lg].set, &s1); uir_db_set(&db, db.fam[ves < 0 ? 0 : ves].set, &s2);
    printf("testli %d, LG aile %d (%s), Vestel aile %d (%s)\n", testli, lg, s1.ad, ves, s2.ad);
    /* marka indeksi: alfabetik, kodlar gecerli, harf tablosu tutarli */
    char onceki[24] = "";
    for(int i = 0; i < db.h.n_marka; i++) {
        UirMarka m; uint16_t k[64];
        if(!uir_db_marka(&db, i, &m)) { hata++; continue; }
        if(strcasecmp(m.ad, onceki) < 0) { printf("sira bozuk %s < %s\n", m.ad, onceki); hata++; }
        strcpy(onceki, m.ad);
        uint16_t n = uir_db_marka_kodlari(&db, &m, k, 64);
        if(n != m.sayi) hata++;
        for(int j = 0; j < n; j++) if((k[j] & 0x8000) ? (k[j] & 0x7FFF) >= db.h.n_hamset : k[j] >= db.h.n_fam) hata++;
    }
    for(int c = 0; c < 26; c++) {
        int h = db.h.harf[c];
        if(h < db.h.n_marka) { UirMarka m; uir_db_marka(&db, h, &m); if(toupper((unsigned char)m.ad[0]) < 'A' + c) hata++; }
    }
    printf("marka %u, marka kodu %u\n", db.h.n_marka, db.h.n_mkod);
    uint16_t n = uir_db_komutlar(&db, &db.fam[ves], c, 512);
    for(int j = 0; j < n && j < 12; j++) printf("  %02X %s\n", c[j].command, c[j].ad == UIR_AD_YOK ? "?" : uir_db_ad(&db, c[j].ad));
    int ham_hata = 0, tara = 0;
    for(int i = 0; i < db.h.n_hamset; i++) {
        UirHamSet* r = &db.hamset[i];
        tara += __builtin_popcount(r->tara);
        for(int j = 0; j < r->ham_count; j++) {
            UirHam h; if(!uir_db_ham(&db, r->ham_first + j, &h)) { ham_hata++; continue; }
            uint32_t* t = malloc(h.n * 4); if(!uir_db_ham_sureler(&db, &h, t) || t[0] == 0) ham_hata++;
            if(i == 0 && j == 0) printf("ilk ham: %s %s n=%u f=%u t=%u,%u,%u\n", r->ad, uir_db_ad(&db, h.ad), h.n, h.frekans, t[0], t[1], t[2]);
            free(t);
        }
    }
    printf("hamset %u, taranacak %d, ham hata %d\n", db.h.n_hamset, tara, ham_hata); hata += ham_hata;
    printf("HATA %d\n", hata);
    uir_db_kapat(&db); fclose(f); return hata != 0;
}
