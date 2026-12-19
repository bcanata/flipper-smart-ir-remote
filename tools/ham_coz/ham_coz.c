/* Ham IR zamanlamalarini Flipper'in kendi kod cozuculerinden gecirir.
 * Girdi (stdin): her satir "<id> <frekans> <sure1> <sure2> ..." (mikrosaniye, ilk sure isik/mark)
 * Cikti: "<id> <protokol> <adres> <komut>" ya da "<id> -" */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include "infrared.h"

int main(void) {
    InfraredDecoderHandler* d = infrared_alloc_decoder();
    static char satir[1 << 20];
    while(fgets(satir, sizeof(satir), stdin)) {
        char* p = satir;
        char id[64];
        int n;
        unsigned frek;
        if(sscanf(p, "%63s %u%n", id, &frek, &n) != 2) continue;
        p += n;
        infrared_reset_decoder(d);
        const InfraredMessage* sonuc = NULL;
        bool seviye = true;
        char* son;
        for(long t = strtol(p, &son, 10); son != p; t = strtol(p, &son, 10)) {
            p = son;
            const InfraredMessage* m = infrared_decode(d, seviye, (uint32_t)(t < 0 ? -t : t));
            if(m && !sonuc) sonuc = m;
            seviye = !seviye;
            if(sonuc) break;
        }
        if(!sonuc) {
            /* kapanis: uzun bosluk ver */
            const InfraredMessage* m = infrared_decode(d, seviye, 100000);
            if(!m) m = infrared_check_decoder_ready(d);
            sonuc = m;
        }
        if(sonuc)
            printf("%s %s %08X %08X\n", id, infrared_get_protocol_name(sonuc->protocol),
                   (unsigned)sonuc->address, (unsigned)sonuc->command);
        else
            printf("%s -\n", id);
    }
    infrared_free_decoder(d);
    return 0;
}
