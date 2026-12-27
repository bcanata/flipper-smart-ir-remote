/* Isitici/vantilator: ayni kod bir kez taranir, atlanan her kumandaya listeden ulasilir.
 * cc -I.. tekrar_test.c ../uir_db.c && ./a.out */
#include <stdio.h>
#include <string.h>
#include "uir_db.h"
static bool oku(void* c, uint32_t off, void* b, size_t n) {
    return fseek(c, off, SEEK_SET) == 0 && fread(b, 1, n, c) == n;
}
int main(int argc, char** argv) {
    FILE* f = fopen(argc > 1 ? argv[1] : "../files/isitici.uir", "rb");
    UirDb db;
    if(!f || !uir_db_ac(&db, oku, f)) return puts("ACILAMADI"), 1;
    int hata = 0;
    for(int t = 0; t < 3; t++) {
        int tara = 0, tekrar = 0, ulasilmaz = 0, enbuyuk = 0, testli = 0;
        for(int i = 0; i < db.h.n_hamset; i++) {
            UirHamSet* x = &db.hamset[i];
            uint16_t a[UIR_BENZER_MAX], b[UIR_BENZER_MAX], na, nb;
            if(x->test[t] == 0xFFFF) continue;
            testli++;
            if(!uir_db_ham_bas(&db, x->test[t], a, &na)) { hata++; continue; }
            int temsil = 0, grup = 0;
            for(int j = 0; j < db.h.n_hamset; j++) {
                UirHamSet* y = &db.hamset[j];
                if(y->test[t] == 0xFFFF || !uir_db_ham_bas(&db, y->test[t], b, &nb)) continue;
                if(!uir_sure_benzer(a, na, b, nb) && i != j) continue;
                grup++;
                if(y->tara >> t & 1) { temsil++; if((x->tara >> t & 1) && j < i) tekrar++; }
            }
            if(x->tara >> t & 1) { tara++; if(grup > enbuyuk) enbuyuk = grup; }
            if(!temsil) { ulasilmaz++; printf("ulasilmaz: %s\n", x->ad); }
        }
        printf("test %d: testli %d, taranan %d, tekrar %d, ulasilmaz %d, en buyuk grup %d\n", t, testli, tara, tekrar, ulasilmaz, enbuyuk);
        hata += tekrar + ulasilmaz;
    }
    printf("HATA %d\n", hata);
    uir_db_kapat(&db); fclose(f);
    return hata != 0;
}
