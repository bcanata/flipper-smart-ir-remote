/* stdin: "<kod> <adres> <komut>" -> uretilen sureler */
#include <stdio.h>
#include "uir_kod.h"
int main(void) {
    unsigned k, a, c; uint32_t t[256];
    while(scanf("%u %u %u", &k, &a, &c) == 3) {
        uint16_t n = uir_kod_uret(k, a, c, t, 256);
        for(int i = 0; i < n; i++) printf("%u ", t[i]);
        printf("\n");
    }
}
