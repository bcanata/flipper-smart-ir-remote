#!/usr/bin/env python3
"""Flipper-IRDB TV dosyalarından Akıllı IR Kumanda veritabanı üretir: files/tv.uir

Kullanım: db_uret.py <Flipper-IRDB kökü> [tv.ir ...] > rapor
  - Kod ailesi = (protokol, adres). Aynı dosyalarda birlikte geçen aileler
    (>=3 dosya ve küçük ailenin >= %50'si) tek "kumanda seti"ne birleşir.
  - Her komutun adı kanonik ada çevrilip çoğunluk oyuyla seçilir; adsızlar 0xFF.
  - Sıralama: Türkiye'de yaygın aileler önce, sonra dosya sayısı.
  - Ham (raw) sinyaller bu sürümde alınmaz.

İkili biçim (little-endian), C tarafı: uir_db.h ile birebir aynı olmalı.
"""
import collections
import os
import re
import struct
import sys

# Tekrarlanabilir cikti: kume/sozluk sirasi PYTHONHASHSEED'e bagli; sabitlenmezse her calistirmada
# esit sayili markalar farkli siralanir ve tv.uir degisir.
if os.environ.get("PYTHONHASHSEED") != "0":
    os.execve(sys.executable, [sys.executable] + sys.argv, dict(os.environ, PYTHONHASHSEED="0"))

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from ortak import FLIPPER_AD, KANON, KANON_ISI, kanonik, kanonik_isi, oku_tum  # noqa: E402

HDR = struct.Struct("<4sHHHHHHIIIIIIHHIIII")  # 60 bayt (v2)
HDR2 = struct.Struct("<HHII27HH")  # 68 bayt (v4): n_marka, n_mkod, off_marka, off_mkod, harf[27], pad
MARKA = struct.Struct("<24sHHHH")  # 32: ad, kod_ilk, kod_sayi, dosya, pad
MKOD = struct.Struct("<H")  # aile indeksi ya da 0x8000|ham set indeksi
MARKA_KOD_MAX = 24
MARKA_DEGIL = re.compile(r"^(tv|ek|unknown|brandunknown|unknownbrand|generic|universal.*|remote.*|hotels?|"
                         r"misc.*|other|various|noname|audio|projectors?|tvs?|soundbars?|speakers?|"
                         r"heaters?|fans?|fireplaces?|cable.?boxes|dvb.?t|tv.?tuner|streaming.?devices|cd.?players)$", re.I)
RSET = struct.Struct("<32sHHHHHHBBH")  # 48: ad, raw_first, raw_count, test[3], tara, kod, pad, adres
RAW = struct.Struct("<IHBBIf")  # 16: veri ofseti, sure sayisi, ad, pad, frekans, duty
SET = struct.Struct("<32sHBBHH")  # 40
FAM = struct.Struct("<BBHIIHHIII")  # 28
CMD = struct.Struct("<IBBH")  # 8
PROTO_LEN, NAME_LEN = 16, 12
assert (HDR.size, SET.size, FAM.size, CMD.size, RSET.size, RAW.size) == (60, 40, 28, 8, 48, 16)
HAM_COZ = os.environ.get("UIR_HAM_COZ") or os.path.join(os.path.dirname(os.path.abspath(__file__)), "ham_coz", "ham_coz")
KOD_ID = {"JVC": 1, "Sharp": 2, "Mitsubishi": 3, "Thomson": 4, "Denon": 5}  # uir_kod.h ile ayni
TR_MARKA = re.compile(r"grundig|vestel|ar[cç]elik|beko|regal|finlux|telefunken|seg|sunny|altus|profilo|nordmende|hitachi|jvc|toshiba", re.I)

TEST = ("power", "mute", "vol_up")
# Isitici/vantilatorde ses yok: ayni uc yuvaya zararsiz ve gozle gorulen tuslar konur (uni_ir.c test_ad ile ayni sira)
TEST_ISI = ("Power", "Swing", "Timer")
TEST_YEDEK = {"Power": "Power_off"}  # ac/kapa ayri olan kumandalarda acik cihazi kapatan tus denenir


def test_tusu(t, tuslar):
    """t yuvasinda denenecek tusun adi; yoksa None"""
    return t if t in tuslar else TEST_YEDEK[t] if TEST_YEDEK.get(t) in tuslar else None


def benzer(a, b):
    """Iki ham kayit ayni kod mu? uir_db.c uir_sure_benzer ile birebir ayni kural olmali."""
    n = min(len(a), len(b), 160)
    if n < 16 or (len(a) != len(b) and n < 24):
        return False
    return all((x > 5000 and y > 5000) or abs(x - y) <= max(150, max(x, y) // 4) for x, y in zip(a[:n], b[:n]))


def varyantlar(dosyalar):
    """(dosya, protokol, adres) -> varyant no. NEC 0x0000 gibi genel adresleri onlarca farkli cihaz kullanir;
    tuslari celisen dosyalar ayni ailede birlesmesin, ortak tusu olan ve celismeyenler birlessin."""
    tus = collections.defaultdict(dict)
    for rel, sigs in dosyalar.items():
        for s in sigs:
            if s["type"] == "parsed":
                tus[(rel, s["protocol"], hex_u32(s["address"]))].setdefault(kanonik(s["name"]), hex_u32(s["command"]))
    kume, sonuc = collections.defaultdict(list), {}
    for (rel, p, adr), t in sorted(tus.items(), key=lambda x: (-len(x[1]), x[0])):
        en, en_i = 0, None
        for i, k in enumerate(kume[(p, adr)]):
            ters = {c: n for n, c in k.items()}
            celiski = any(k.get(n, c) != c or ters.get(c, n) != n for n, c in t.items())
            ortak_say = sum(k.get(n) == c for n, c in t.items())
            if not celiski and ortak_say > en:
                en, en_i = ortak_say, i
        if en_i is None:
            en_i = len(kume[(p, adr)])
            kume[(p, adr)].append({})
        kume[(p, adr)][en_i].update(t)
        sonuc[(rel, p, adr)] = en_i
    return sonuc
TURKIYE = [  # önce denenecek aileler (Vestel, Arçelik/Grundig, Samsung, LG ...)
    ("RC5", 0x01), ("RC5", 0x00), ("RC5", 0x03), ("NECext", 0x7F00), ("NECext", 0x0000),
    ("Samsung32", 0x07), ("NEC", 0x04), ("NECext", 0x7D02), ("NEC", 0x40), ("RC6", 0x00),
]
GURULTU = re.compile(r"^(tv|ek|unknown|generic|universal.*|remote.*|tv[-_ ].*|audio|projectors?|brandunknown)$", re.I)
AD_SIRA = list(KANON.keys())
AD_SIRA = [a for a in AD_SIRA if a in FLIPPER_AD]


AD_MAX = 22  # Flipper ekraninda basliga sigan uzunluk


def _kisa_ad(markalar):
    """en fazla iki marka, AD_MAX karakter"""
    ad = "/".join(markalar)
    if len(ad) > AD_MAX and markalar:
        ad = markalar[0]
    return ad[:AD_MAX]


def hex_u32(s):
    b = bytes(int(x, 16) for x in s.split())[:4].ljust(4, b"\0")
    return struct.unpack("<I", b)[0]


def marka(rel):
    p = rel.split(os.sep)
    if p[0] == "_Converted_" and len(p) > 3:
        m = p[3]
    elif p[0] not in ("_Converted_", "ek") and len(p) > 2:  # <Kategori>/<Marka>/...
        m = p[1]
    else:
        m = os.path.splitext(p[-1])[0]
    m = re.sub(r"[^A-Za-z0-9 .+-]", "", m).strip()
    return m[:1].upper() + m[1:].lower() if m.isupper() and len(m) > 3 else m


def main():
    kategori = "tv"
    argv = sys.argv[1:]
    cikti_dizin = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "files")
    while argv and argv[0].startswith("--"):
        o = argv.pop(0)
        if o.startswith("--kategori="):
            kategori = o.split("=", 1)[1]
        elif o.startswith("--cikti="):
            cikti_dizin = o.split("=", 1)[1]
    kok = argv[0]
    dosyalar = oku_tum(kok, kategori)
    global TURKIYE, TEST, AD_SIRA, FLIPPER_AD, kanonik
    if kategori == "isitici":
        TEST, AD_SIRA, kanonik = TEST_ISI, list(KANON_ISI), kanonik_isi
        FLIPPER_AD = {a: a for a in AD_SIRA}
    if kategori != "tv":
        TURKIYE = []  # Turkiye onceligi yalniz TV aileleri icin
    for ek in argv[1:]:  # Flipper'ın kendi tv.ir / audio.ir / projectors.ir dosyaları
        from ortak import _parse
        dosyalar["ek/" + os.path.basename(ek)] = _parse(ek)

    ham_coz(dosyalar)
    import protokol_bul
    print("protokol bulma:", dict(protokol_bul.coz(dosyalar, HAM_COZ)), file=sys.stderr)

    if kategori == "isitici":  # ozel adlar: ad tablosu 1 bayt, en sik gecenler
        say = collections.Counter(kanonik(s["name"]) for sigs in dosyalar.values() for s in sigs)
        AD_SIRA += [a for a, _ in sorted(say.items(), key=lambda x: (-x[1], str(x[0]))) if a and a not in FLIPPER_AD][:250 - len(AD_SIRA)]
        FLIPPER_AD = {a: a for a in AD_SIRA}
    vary = varyantlar(dosyalar) if kategori == "isitici" else None

    def anahtar(rel, s):
        a = (s["protocol"], hex_u32(s["address"]))
        return a + (vary[(rel,) + a],) if vary else a

    aile_dosya = collections.defaultdict(set)
    oy = collections.defaultdict(lambda: collections.defaultdict(collections.Counter))
    for rel, sigs in dosyalar.items():
        for s in sigs:
            if s["type"] != "parsed":
                continue
            a = anahtar(rel, s)
            aile_dosya[a].add(rel)
            oy[a][hex_u32(s["command"])][kanonik(s["name"])] += 1

    # birliktelik -> birleşik kümeler (union-find)
    ebeveyn = {a: a for a in aile_dosya}

    def bul(x):
        while ebeveyn[x] != x:
            ebeveyn[x] = ebeveyn[ebeveyn[x]]
            x = ebeveyn[x]
        return x

    bir = collections.Counter()
    for rel, sigs in dosyalar.items():
        aa = sorted({anahtar(rel, s) for s in sigs if s["type"] == "parsed"})
        for i in range(len(aa)):
            for j in range(i + 1, len(aa)):
                bir[(aa[i], aa[j])] += 1
    for (x, y), n in bir.items():
        if n >= 3 and n / min(len(aile_dosya[x]), len(aile_dosya[y])) >= 0.5:
            ebeveyn[bul(x)] = bul(y)

    kumeler = collections.defaultdict(list)
    for a in aile_dosya:
        kumeler[bul(a)].append(a)

    def aile_puan(a):
        return len(aile_dosya[a])

    def kume_puan(k):
        dosya = set().union(*(aile_dosya[a] for a in k))
        tr = any(a in TURKIYE for a in k)
        tr_sira = min((TURKIYE.index(a) for a in k if a in TURKIYE), default=99)
        return (0 if tr else 1, tr_sira, -len(dosya))

    kume_list = sorted(kumeler.values(), key=kume_puan)
    for k in kume_list:
        k.sort(key=lambda a: -aile_puan(a))
    # tek ailede 255'ten fazla olamaz
    assert all(len(k) < 256 for k in kume_list)

    protos = sorted({a[0] for a in aile_dosya})
    ad_idx = {a: i for i, a in enumerate(AD_SIRA)}

    setler, aileler, komutlar = [], [], []
    for si, k in enumerate(kume_list):
        dosya = set().union(*(aile_dosya[a] for a in k))
        markalar = collections.Counter(m for m in (marka(r) for r in dosya)
                                       if m and not GURULTU.search(m))
        ad = _kisa_ad([m for m, _ in markalar.most_common(2)]) or "Bilinmeyen"
        setler.append(dict(ad=ad, fam_first=len(aileler), fam_count=len(k), files=len(dosya)))
        for a in k:
            cs = []
            for cmd, c in oy[a].items():
                adlar = [(n, v) for n, v in c.most_common() if n in ad_idx]
                isim = adlar[0][0] if adlar else None
                oy_say = adlar[0][1] if adlar else 0
                cs.append((cmd, isim, oy_say))
            # aynı kanonik ad birden çok komuta düşerse en çok oyu alan kalır, diğeri adsız
            en_iyi = {}
            for cmd, isim, v in cs:
                if isim and (isim not in en_iyi or v > en_iyi[isim][1]):
                    en_iyi[isim] = (cmd, v)
            cs = [(cmd, isim if isim and en_iyi[isim][0] == cmd else None, v) for cmd, isim, v in cs]
            cs.sort(key=lambda x: (x[1] is None, ad_idx.get(x[1], 999), x[0]))
            test = {t: en_iyi[test_tusu(t, en_iyi)][0] for t in TEST if test_tusu(t, en_iyi)}
            mask = sum(1 << i for i, t in enumerate(TEST) if t in test)
            aileler.append(dict(anahtar=a, proto=protos.index(a[0]), proto_ad=a[0], mask=mask, set=si, addr=a[1],
                                cmd_first=len(komutlar), cmd_count=len(cs), files=len(aile_dosya[a]),
                                test=[test.get(t, 0) for t in TEST]))
            for cmd, isim, v in cs:
                komutlar.append(dict(cmd=cmd, ad=ad_idx[isim] if isim else 0xFF, oy=min(v, 255)))

    hamsetler, hamlar, ham_veri = ham_setleri(dosyalar, ad_idx)
    markalar, mkod, harf = marka_indeksi(aileler, aile_dosya, hamsetler)

    off_proto = HDR.size + HDR2.size
    off_name = off_proto + PROTO_LEN * len(protos)
    off_set = off_name + NAME_LEN * len(AD_SIRA)
    off_fam = off_set + SET.size * len(setler)
    off_cmd = off_fam + FAM.size * len(aileler)
    off_rset = off_cmd + CMD.size * len(komutlar)
    off_raw = off_rset + RSET.size * len(hamsetler)
    off_veri = off_raw + RAW.size * len(hamlar)
    off_marka = off_veri + len(ham_veri)
    off_mkod = off_marka + MARKA.size * len(markalar)
    out = bytearray(HDR.pack(b"UIR1", 4, len(protos), len(AD_SIRA), len(setler), len(aileler), 0,
                             len(komutlar), off_proto, off_name, off_set, off_fam, off_cmd,
                             len(hamsetler), 0, len(hamlar), off_rset, off_raw, off_veri))
    out += HDR2.pack(len(markalar), len(mkod), off_marka, off_mkod, *harf, 0)
    for p in protos:
        out += p.encode()[:PROTO_LEN - 1].ljust(PROTO_LEN, b"\0")
    for a in AD_SIRA:
        out += FLIPPER_AD[a].encode()[:NAME_LEN - 1].ljust(NAME_LEN, b"\0")
    for s in setler:
        out += SET.pack(s["ad"].encode().ljust(32, b"\0"), s["fam_first"], s["fam_count"], 0, s["files"], 0)
    for f in aileler:
        out += FAM.pack(f["proto"], f["mask"], f["set"], f["addr"], f["cmd_first"], f["cmd_count"],
                        f["files"], *f["test"])
    for c in komutlar:
        out += CMD.pack(c["cmd"], c["ad"], c["oy"], 0)
    for r in hamsetler:
        out += RSET.pack(r["ad"].encode()[:31].ljust(32, b"\0"), r["first"], r["count"], *r["test"], r["tara"],
                         r["kod"], 0, r["adres"])
    for h in hamlar:
        out += RAW.pack(off_veri + h["off"], h["n"], h["ad"], h["komut"], h["frek"], h["duty"])
    out += ham_veri
    for m in markalar:
        out += MARKA.pack(m["ad"].encode()[:23].ljust(24, b"\0"), m["ilk"], m["sayi"], m["dosya"], 0)
    for k in mkod:
        out += MKOD.pack(k)

    os.makedirs(cikti_dizin, exist_ok=True)
    hedef = os.path.join(cikti_dizin, f"{kategori}.uir")
    open(hedef, "wb").write(out)
    dogrula(hedef, protos, setler, aileler, komutlar)
    dogrula_ham(hedef, hamsetler, hamlar)
    dogrula_marka(hedef, markalar, mkod, len(aileler), len(hamsetler))

    print(f"{kategori}.uir: {len(out)} bayt, set {len(setler)}, aile {len(aileler)}, komut {len(komutlar)}, "
          f"testli aile {sum(1 for f in aileler if f['mask'])}, ham set {len(hamsetler)}, ham sinyal {len(hamlar)}, "
          f"taranacak ham (power/mute/vol+): {[sum(1 for r in hamsetler if r['tara'] >> i & 1) for i in range(3)]}")
    for s in setler[:15]:
        ff = aileler[s["fam_first"]]
        print(f"  {s['ad']:32s} dosya {s['files']:3d}  {ff['proto_ad']} {ff['addr']:#06x}  aile {s['fam_count']}")


def ham_coz(dosyalar):
    """Ham sinyalleri Flipper'in kod cozuculerinden gecirir; cozulenleri 'parsed' yapar."""
    import subprocess
    ham = [s for sigs in dosyalar.values() for s in sigs if s["type"] == "raw"]
    if not os.path.exists(HAM_COZ):
        sys.exit(f"ham_coz yok: {HAM_COZ} (tools/ham_coz/derle.sh ile derleyin)")
    girdi = "".join(f"{i} {s.get('frequency', '38000')} {s['data']}\n" for i, s in enumerate(ham))
    cikti = subprocess.run([HAM_COZ], input=girdi, capture_output=True, text=True, check=True).stdout
    coz = 0
    for satir in cikti.splitlines():
        p = satir.split()
        if len(p) == 4:
            s = ham[int(p[0])]
            le = lambda h: " ".join(f"{b:02X}" for b in struct.pack("<I", int(h, 16)))
            s.update(type="parsed", protocol=p[1], address=le(p[2]), command=le(p[3]), cozuldu="1")
            coz += 1
    print(f"ham sinyal {len(ham)}, Flipper cozuculeriyle cozulen {coz}", file=sys.stderr)


def ham_setleri(dosyalar, ad_idx):
    """Cozulemeyen ham sinyallerden kumanda setleri.
    Protokolu bulunanlar (s["ham_aile"]) dosyalar arasi aileye, kalanlar dosya basina gruplanir.
    Her ad icin en cok gecen komutun zamanlamasi temsilci olur; tarama icin test imzasi tekil."""
    setler, hamlar, veri = [], [], bytearray()
    goruldu = [set(), set(), set()]
    gruplar = collections.defaultdict(lambda: {"dosya": set(), "tus": collections.defaultdict(list)})
    for rel, sigs in dosyalar.items():
        for s in sigs:
            if s["type"] != "raw" or s.get("atla"):
                continue
            k = kanonik(s["name"])
            if k not in ad_idx:
                continue
            t = [abs(int(x)) for x in s["data"].split()]
            if not 4 <= len(t) <= 1024:
                continue
            # isitici: farkli cihazlar ayni bicimi paylasiyor, dosya basina ayri tutulur
            anahtar = (("aile",) + tuple(map(str, s["ham_aile"])) if "ham_aile" in s and TEST is not TEST_ISI else
                       ("dosya", rel))
            g = gruplar[anahtar]
            g["dosya"].add(rel)
            g["ham_aile"] = s.get("ham_aile")
            g["tus"][k].append((s.get("ham_komut"), t, int(float(s.get("frequency", 38000))),
                                float(s.get("duty_cycle", 0.33))))
    adaylar = []
    for anahtar, g in gruplar.items():
        tuslar = {}
        for k, liste in g["tus"].items():
            sayac = collections.Counter(x[0] for x in liste)
            en = sayac.most_common(1)[0][0]
            tuslar[k] = next(x[1:] for x in liste if x[0] == en) + ((en or 0) & 0xFF,)
        # isitici: deneme tusu olmayan kumanda taranmaz ama marka listesinden acilabilir
        if not any(test_tusu(t, tuslar) for t in TEST) and not (TEST is TEST_ISI and len(tuslar) > 1):
            continue
        markalar = collections.Counter(m for m in (marka(r) for r in g["dosya"]) if m and not GURULTU.search(m))
        mk = "/".join(m for m, _ in markalar.most_common(2)) or "?"
        if anahtar[0] == "aile":
            ad_p, adr = g["ham_aile"]
            ad = f"{ad_p} a:{adr:X} {mk}" if isinstance(adr, int) else f"{ad_p} {mk}"
        else:
            rel = anahtar[1]
            stem = os.path.splitext(os.path.basename(rel))[0]
            ad = stem if mk.lower() in stem.lower() else f"{mk} {stem}"
        tr = 0 if any(TR_MARKA.search(r) for r in g["dosya"]) else 1
        kod, adres = 0, 0
        if anahtar[0] == "aile" and g["ham_aile"][0] in KOD_ID and isinstance(g["ham_aile"][1], int):
            kod, adres = KOD_ID[g["ham_aile"][0]], g["ham_aile"][1]
        adaylar.append((tr, anahtar[0] != "aile", -len(g["dosya"]), ad, re.sub(r"[^\x20-\x7e]", "", ad), tuslar, kod, adres,
                        frozenset(g["dosya"])))
    adaylar.sort(key=lambda x: x[:4])
    if TEST is TEST_ISI:  # Power kodunu en cok kumandanin paylastigi setler once
        pw = [x[5].get(test_tusu("Power", x[5]) or "", ((),))[0] for x in adaylar]
        say = [sum(benzer(p, q) for q in pw) for p in pw]
        adaylar = [x for _, x in sorted(zip(say, adaylar), key=lambda y: -y[0])]
    for *_, ad, tuslar, kod, adres, dosyalar_ in adaylar:
        tara = 0
        for i, t in enumerate(test_tusu(t, tuslar) for t in TEST):
            if t:
                if TEST is TEST_ISI:  # ayni kodu bir kez dene: her tekrar cihazi yeniden acip kapatir
                    sure = tuple(min(x, 65535) for x in tuslar[t][0])
                    if not any(benzer(e, sure) for e in goruldu[i]):
                        goruldu[i].add(sure)
                        tara |= 1 << i
                    continue
                imza = tuple(round(x / 100) for x in tuslar[t][0][:64])
                if imza not in goruldu[i]:
                    goruldu[i].add(imza)
                    tara |= 1 << i
        sira = sorted(tuslar, key=lambda k: AD_SIRA.index(k))
        first = len(hamlar)
        for k in sira:
            t, frek, duty, komut = tuslar[k]
            hamlar.append(dict(off=len(veri), n=len(t), ad=ad_idx[k], frek=frek, duty=duty, komut=komut))
            veri += struct.pack(f"<{len(t)}H", *(min(x, 65535) for x in t))
        test = [first + sira.index(t) if t else 0xFFFF for t in (test_tusu(t, tuslar) for t in TEST)]
        setler.append(dict(ad=("~ " + ad)[:AD_MAX], first=first, count=len(sira), test=test, tara=tara, kod=kod, adres=adres,
                           dosyalar=dosyalar_))
    return setler, hamlar, veri


def marka_anahtar(m):
    return re.sub(r"[^a-z0-9]", "", m.lower())


def marka_indeksi(aileler, aile_dosya, hamsetler):
    """Marka -> o markanin dosyalarinda gecen aileler ve ham setler (en cok dosyada gecen once).
    Ayni markanin farkli yazimlari (SHARP/Sharp) birlesir; marka olmayan adlar atilir."""
    dosya_marka = {}
    yazim = collections.defaultdict(collections.Counter)
    tum_dosyalar = set().union(*(aile_dosya.values())) if aile_dosya else set()
    for r in hamsetler:
        tum_dosyalar |= r["dosyalar"]
    for rel in tum_dosyalar:
        m = marka(rel)
        if not m or MARKA_DEGIL.search(m) or GURULTU.search(m) or not re.search(r"[A-Za-z]", m):
            continue
        k = marka_anahtar(m)
        if len(k) < 2:
            continue
        dosya_marka[rel] = k
        yazim[k][m] += 1
    kodlar = collections.defaultdict(collections.Counter)  # marka -> {kod: dosya sayisi}
    dosya_say = collections.Counter(dosya_marka.values())
    for i, f in enumerate(aileler):
        for rel in aile_dosya[f["anahtar"]]:
            if rel in dosya_marka:
                kodlar[dosya_marka[rel]][i] += 1
    for j, r in enumerate(hamsetler):
        for rel in r["dosyalar"]:
            if rel in dosya_marka:
                kodlar[dosya_marka[rel]][0x8000 | j] += 1

    def gorunen(k):
        adaylar = yazim[k].most_common()
        karisik = [m for m, _ in adaylar if not m.isupper() and not m.islower()]
        m = karisik[0] if karisik else adaylar[0][0]
        return m[:1].upper() + m[1:].lower() if m.isupper() and len(m) > 3 else m[:1].upper() + m[1:]

    sirali = sorted((k for k in kodlar), key=lambda k: gorunen(k).casefold())
    markalar, mkod = [], []
    for k in sirali:
        sira = [kod for kod, _ in sorted(kodlar[k].items(), key=lambda x: (-x[1], x[0]))][:MARKA_KOD_MAX]
        markalar.append(dict(ad=gorunen(k)[:23], ilk=len(mkod), sayi=len(sira), dosya=dosya_say[k]))
        mkod += sira
    harf = []
    for i in range(26):
        c = chr(ord("A") + i)
        harf.append(next((j for j, m in enumerate(markalar) if m["ad"][:1].upper() >= c), len(markalar)))
    harf.append(len(markalar))
    print(f"marka: {len(markalar)}, en cok kod: {max((m['sayi'] for m in markalar), default=0)}", file=sys.stderr)
    return markalar, mkod, harf


def dogrula_marka(yol, markalar, mkod, n_fam, n_hamset):
    b = open(yol, "rb").read()
    n_m, n_k, o_m, o_k, *harf = HDR2.unpack_from(b, HDR.size)
    assert (n_m, n_k) == (len(markalar), len(mkod))
    assert o_k + n_k * MKOD.size == len(b)
    onceki = ""
    for i, m in enumerate(markalar):
        ad, ilk, sayi, dosya, _ = MARKA.unpack_from(b, o_m + i * MARKA.size)
        ad = ad.rstrip(b"\0").decode()
        assert ad == m["ad"] and ilk + sayi <= n_k and ad.casefold() >= onceki.casefold()
        onceki = ad
        for j in range(sayi):
            k = MKOD.unpack_from(b, o_k + (ilk + j) * 2)[0]
            assert (k & 0x7FFF) < (n_hamset if k & 0x8000 else n_fam)


def dogrula_ham(yol, hamsetler, hamlar):
    b = open(yol, "rb").read()
    h = HDR.unpack_from(b, 0)
    n_rset, _, n_raw, o_rs, o_r, o_v = h[13:19]
    assert (n_rset, n_raw) == (len(hamsetler), len(hamlar))
    for i, r in enumerate(hamsetler):
        x = RSET.unpack_from(b, o_rs + i * RSET.size)
        assert x[1:4] == (r["first"], r["count"], r["test"][0]) and x[6] == r["tara"]
    son = o_v
    for i, hh in enumerate(hamlar):
        off, n, ad, _, frek, _ = RAW.unpack_from(b, o_r + i * RAW.size)
        assert n == hh["n"] and ad == hh["ad"] and frek == hh["frek"]
        assert off + 2 * n <= len(b)
        son = max(son, off + 2 * n)
    assert son == HDR2.unpack_from(b, HDR.size)[2]  # ham veriden hemen sonra marka tablosu


def dogrula(yol, protos, setler, aileler, komutlar):
    """Üretilen dosyayı geri okuyup bellektekiyle karşılaştırır (C okuyucusunun aynası)."""
    b = open(yol, "rb").read()
    h = HDR.unpack_from(b, 0)
    assert h[0] == b"UIR1" and h[1] == 4
    n_proto, n_name, n_set, n_fam, _, n_cmd, o_p, o_n, o_s, o_f, o_c = h[2:13]
    assert (n_proto, n_set, n_fam, n_cmd) == (len(protos), len(setler), len(aileler), len(komutlar))
    assert o_c + n_cmd * CMD.size == h[16]
    assert o_p == HDR.size + HDR2.size
    for i, p in enumerate(protos):
        assert b[o_p + i * PROTO_LEN:o_p + (i + 1) * PROTO_LEN].rstrip(b"\0").decode() == p
    for i, f in enumerate(aileler):
        r = FAM.unpack_from(b, o_f + i * FAM.size)
        assert r[0] == f["proto"] and r[2] == f["set"] and r[3] == f["addr"] and r[5] == f["cmd_count"]
        s = SET.unpack_from(b, o_s + f["set"] * SET.size)
        assert s[1] <= i < s[1] + s[2]
        for t, (bit, val) in enumerate(zip((1, 2, 4), r[7:10])):
            if r[1] & bit:
                cmds = [CMD.unpack_from(b, o_c + (r[4] + j) * CMD.size)[0] for j in range(r[5])]
                assert val in cmds
    for i, c in enumerate(komutlar):
        assert CMD.unpack_from(b, o_c + i * CMD.size)[:2] == (c["cmd"], c["ad"])


if __name__ == "__main__":
    main()
