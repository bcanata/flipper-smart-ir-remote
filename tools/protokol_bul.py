"""Flipper'ın çözemediği ham sinyallerde protokol bulma.

1) NEC benzeri 32 bit (başlığı standart dışı: Pioneer, Emerson, Onida ...):
   kontrol baytları geçerliyse parsed NEC / NECext / Pioneer kaydına çevrilir.
2) Süreleri ölçek hatalı Sony (SIRC ~4x): ölçek düzeltilip Flipper çözücüsüne verilir.
2b) Işıkları uzun/boşlukları kısa kaydedilmiş RC5 (Grundig, Grandin, Hisense): kayma
   δ = (kısa ışık - kısa boşluk)/2 düzeltilip T=889'a ölçeklenir; bir dosyada en az 3
   sinyal aynı (protokol, adres)'te buluşursa kabul edilir.
3) Kalan yapısı belli sinyaller (Sharp/Denon, Mitsubishi, JVC, Thomson, bifaz ...)
   'ham aile' anahtarı alır: (protokol, yapı imzası, adres). Flipper bu protokolleri
   kodlayamadığı için ham gönderilir, ama aynı adresli dosyalar tek kumandada birleşir.
"""
import collections
import statistics
import struct
import subprocess

from ham_analiz import analiz, deger


def _le(v):
    return " ".join(f"{b:02X}" for b in struct.pack("<I", v))


def _parsed(s, proto, addr, cmd, neden):
    s.update(type="parsed", protocol=proto, address=_le(addr), command=_le(cmd), cozuldu=neden)


# bilinen yapılar: (ad, tur, bit sayısı, ışık/birim aralığı, b0, b1, alanlar(adres bitleri, komut bitleri))
BILINEN = [
    ("Sharp", "PD", 15, (200, 400), (600, 1000), (1500, 2100), (range(0, 5), range(5, 13))),
    ("Mitsubishi", "PD", 16, (220, 400), (700, 1100), (1800, 2400), (range(0, 8), range(8, 16))),
    ("JVC", "PD", 16, (400, 650), (400, 700), (1400, 1800), (range(0, 8), range(8, 16))),
    # Thomson {33k,500}<1,-4|1,-9>(D:4,T:1,D:1:4,F:6,...): adres = bit 0-3 + bit 5, toggle bit 4
    ("Thomson", "PD", 12, (400, 650), (1700, 2300), (4000, 5000), ((0, 1, 2, 3, 5), range(6, 12))),
]


def _icinde(x, ar):
    return x is not None and ar[0] <= x <= ar[1]


def _bilinen(a):
    for ad, tur, nb, ii, b0, b1, (adr, kom) in BILINEN:
        if a["tur"] == tur and len(a["bits"]) == nb and _icinde(a.get("isik"), ii) \
                and _icinde(a.get("b0"), b0) and _icinde(a.get("b1"), b1):
            bits = a["bits"]
            if ad == "Sharp" and bits[13:15] == [0, 0]:
                ad = "Denon"  # ayni zamanlama, uzanti bitleri 0:2 / 3:2
            return ad, sum(bits[i] << j for j, i in enumerate(adr)), sum(bits[i] << j for j, i in enumerate(kom))
    return None


def _imza(a):
    yuv = lambda x, r=100: None if x is None else int(round(x / r) * r)
    bas = a.get("bas")
    return (a["tur"], bas and (yuv(bas[0], 500), yuv(bas[1], 500)), yuv(a.get("isik") or a.get("bos") or a.get("T")),
            yuv(a.get("b0") or a.get("i0")), yuv(a.get("b1") or a.get("i1")), len(a["bits"]))


def coz(dosyalar, ham_coz_yolu):
    """dosyalar içindeki kalan ham sinyalleri yerinde günceller; istatistik döner."""
    ist = collections.Counter()
    sony = []
    genel = collections.defaultdict(list)  # (dosya, imza) -> [(s, a)]
    for rel, sigs in dosyalar.items():
        for s in sigs:
            if s["type"] != "raw":
                continue
            t = [abs(int(x)) for x in s["data"].split()]
            a = analiz(t)
            if a["tur"] == "PD" and len(a["bits"]) == 32 and a.get("bas") and a["bas"][0] > 7000:
                by = [deger(a["bits"][i * 8:i * 8 + 8]) for i in range(4)]
                if by[2] ^ by[3] == 0xFF:
                    f = float(s.get("frequency", 38000))
                    if by[0] ^ by[1] == 0xFF:
                        _parsed(s, "Pioneer" if f >= 39000 else "NEC", by[0], by[2], "nec-benzeri")
                    else:
                        _parsed(s, "NECext", by[0] | by[1] << 8, by[2] | by[3] << 8, "nec-benzeri")
                    ist["nec-benzeri"] += 1
                    continue
            if a["tur"] == "PW" and (a.get("i1") or 0) > 3500 and (a.get("i0") or 0) > 1500:
                sony.append((s, t, 600.0 / a["i0"]))
                continue
            if a["tur"] == "bos":
                s["atla"] = True  # TV verisi degil (orn. Pinnacle); veritabanina alinmaz
                ist["atlanan"] += 1
                continue
            if a["tur"] in ("PD", "PW", "BP", "PD4") and len(a.get("bits", [])) >= 8:
                b = _bilinen(a) or _ozel(t)
                if b:
                    s["ham_aile"] = (b[0], b[1])
                    s["ham_komut"] = b[2]
                    ist[b[0]] += 1
                else:
                    genel[(rel, _imza(a))].append((s, a))
            elif a["tur"] not in ("bos",):
                oz = _ozel(t)
                if oz:
                    s["ham_aile"] = (oz[0], oz[1])
                    s["ham_komut"] = oz[2]
                    ist[oz[0]] += 1
                else:
                    genel[(rel, ("?",))].append((s, a))
    # ölçekli Sony
    if sony:
        girdi = "".join(f"{i} 40000 " + " ".join(str(round(x * k)) for x in t) + "\n" for i, (_, t, k) in enumerate(sony))
        out = subprocess.run([ham_coz_yolu], input=girdi, capture_output=True, text=True, check=True).stdout
        for satir in out.splitlines():
            p = satir.split()
            if len(p) == 4:
                _parsed(sony[int(p[0])][0], p[1], int(p[2], 16), int(p[3], 16), "olcek")
                ist["sony-olcek"] += 1
    # kaymalı RC5: genel/bilinmeyen adaylar üzerinde dene
    adaylar = [(rel, s) for (rel, _), liste in genel.items() for s, _ in liste]
    kabul_edilen = _kaymali_rc5(adaylar, ham_coz_yolu)
    ist["rc5-kayma"] += len(kabul_edilen)
    # genel: dosya içinde sabit kalan bitler = adres
    for (rel, imza), liste in genel.items():
        liste = [(s, a) for s, a in liste if s["type"] == "raw"]
        if imza == ("?",) or len(liste) < 3:
            continue
        nb = imza[-1]
        sabit = [all(a["bits"][i] == liste[0][1]["bits"][i] for _, a in liste) for i in range(nb)]
        adres = tuple(liste[0][1]["bits"][i] if sabit[i] else None for i in range(nb))
        for s, a in liste:
            s["ham_aile"] = (f"{imza[0]}{nb}", (imza, adres))
            s["ham_komut"] = deger([a["bits"][i] for i in range(nb) if not sabit[i]])
            ist["genel"] += 1
    return ist


def _kayma_duzelt(t, hedef_T=889):
    isik = [x for x in t[0::2] if 0 < x < 5000]
    bos = [x for x in t[1::2] if 0 < x < 5000]
    if not isik or not bos:
        return None
    m1, s1 = min(isik), min(bos)
    m1 = statistics.median([x for x in isik if x < 1.5 * m1])
    s1 = statistics.median([x for x in bos if x < 1.5 * s1])
    T, dl = (m1 + s1) / 2, (m1 - s1) / 2
    k = hedef_T / T
    return [round(max(1, (x - dl if i % 2 == 0 else x + dl)) * k) for i, x in enumerate(t)]


def _kaymali_rc5(adaylar, ham_coz_yolu):
    satir, idx = [], []
    for i, (rel, s) in enumerate(adaylar):
        t = _kayma_duzelt([abs(int(x)) for x in s["data"].split()])
        if t:
            satir.append(f"{i} 36000 " + " ".join(map(str, t)))
            idx.append(i)
    if not satir:
        return []
    out = subprocess.run([ham_coz_yolu], input="\n".join(satir) + "\n", capture_output=True, text=True,
                         check=True).stdout
    coz = {}
    for l in out.splitlines():
        p = l.split()
        if len(p) == 4 and p[1].startswith("RC5"):
            coz[int(p[0])] = (p[1], int(p[2], 16), int(p[3], 16))
    dosya = collections.defaultdict(collections.Counter)
    for i, (pr, ad, _) in coz.items():
        dosya[adaylar[i][0]][(pr, ad)] += 1
    kabul = {rel: c.most_common(1)[0][0] for rel, c in dosya.items() if c.most_common(1)[0][1] >= 3}
    tamam = []
    for i, (pr, ad, kom) in coz.items():
        rel, s = adaylar[i]
        if kabul.get(rel) == (pr, ad):
            _parsed(s, pr, ad, kom, "rc5-kayma")
            tamam.append(s)
    return tamam


def _ara(x, lo, hi):
    return lo <= x <= hi


def _pd_bitler(t, bas, sifir, bir, ayirici):
    """baslik sonrasi (isik, bosluk) ciftlerini 0/1/'|' dizisine cevirir; 10 ms'de durur"""
    out = []
    for i in range(bas, len(t) - 1, 2):
        b = t[i + 1]
        if _ara(b, *sifir):
            out.append(0)
        elif _ara(b, *bir):
            out.append(1)
        elif ayirici and _ara(b, *ayirici):
            out.append("|")
        else:
            break
    return out


def _ozel(t):
    """Ortasinda ayirici olan ya da on darbesi olan cerceveler: Proton, Konka, Sharp(on darbe)."""
    if len(t) < 20:
        return None
    # Proton {38k,500}<1,-1|1,-3>(16,-8,D:8,1,-8,F:8,1,^63m)
    if _ara(t[0], 7000, 9000) and _ara(t[1], 3500, 4700):
        b = _pd_bitler(t, 2, (300, 800), (1200, 2000), (3300, 4800))
        if len(b) >= 17 and b[8] == "|" and "|" not in b[:8] and all(x != "|" for x in b[9:17]):
            return "Proton", deger(b[:8]), deger(b[9:17])
    # Konka {38k,500,msb}<1,-3|1,-5>(6,-6,D:8,F:8,1,-8,1,-46)
    if _ara(t[0], 2600, 3400) and _ara(t[1], 2600, 3400):
        b = _pd_bitler(t, 2, (1200, 1800), (2200, 2900), None)
        if len(b) >= 16:
            return "Konka", deger(b[:8], lsb=False), deger(b[8:16], lsb=False)
    # Sharp/Denon: ilk isigin icinde kisa kesinti (orn. 289 isik, 263 bosluk, 263 isik)
    if t[0] < 400 and t[1] < 400 and t[2] < 400:
        a = analiz([t[0]] + t[3:])
        if a.get("bits"):
            b = _bilinen(a)
            if b and b[0] in ("Sharp", "Denon"):
                return b
    return None
