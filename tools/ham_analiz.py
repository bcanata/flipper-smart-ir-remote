"""Çözülemeyen ham IR sinyallerinin yapısını çıkarır ve kümeler.

Her sinyal için ilk çerçeve (10 ms'den uzun boşluğa kadar) alınır:
  başlık  : ilk ışık/boşluk, bit biriminin ~3 katından uzunsa
  kodlama : PD (darbe aralığı: ışıklar sabit, boşluklar iki değer)
            PW (darbe genişliği: boşluklar sabit, ışıklar iki değer)
            BP (bifaz/Manchester: süreler T ve 2T)
  bitler  : PD/PW'de kısa=0 uzun=1; BP'de yarı-bit dizisinden
Kullanım (modül): analiz(sureler) -> dict
"""
import statistics


def cerceve_esigi(t):
    """tekrar boslugu esigi: bit bosluklarinin en buyugunun ~3 kati (en az 5 ms, en cok 10 ms)"""
    bos = sorted(x for x in t[1::2] if 0 < x < 5000)
    if len(bos) < 4:
        return 10000
    tipik = bos[int(len(bos) * 0.9)]
    return max(5000, min(10000, 3 * tipik))


def cerceveler(t, bosluk=None):
    bosluk = bosluk or cerceve_esigi(t)
    out, cur = [], []
    for i, d in enumerate(t):
        cur.append(d)
        if i % 2 == 1 and d >= bosluk:
            out.append(cur)
            cur = []
    if cur:
        out.append(cur)
    return [c for c in out if len(c) >= 4]


def iki_kume(v):
    """değerleri iki kümeye ayırır (k-means k=2); (kısa_ort, uzun_ort, ayrılabilir)"""
    v = sorted(v)
    if not v:
        return None
    lo, hi = v[0], v[-1]
    if hi < lo * 1.6:
        return (statistics.mean(v), None, False)
    for _ in range(10):
        esik = (lo + hi) / 2
        a = [x for x in v if x < esik]
        b = [x for x in v if x >= esik]
        if not a or not b:
            break
        lo, hi = statistics.mean(a), statistics.mean(b)
    a = [x for x in v if x < (lo + hi) / 2]
    b = [x for x in v if x >= (lo + hi) / 2]
    if lo <= 0 or hi <= 0:
        return (statistics.mean(v), None, False)
    sik = max(statistics.pstdev(a) / lo if len(a) > 1 else 0, statistics.pstdev(b) / hi if len(b) > 1 else 0)
    return (lo, hi, sik < 0.2 and hi > lo * 1.6)


def bifaz(c, T):
    """süreleri T birimine çevirip yarı-bit dizisi üretir; Manchester ise bitler"""
    yari = []
    seviye = 1
    for d in c:
        n = round(d / T)
        if n not in (1, 2) or abs(d - n * T) > 0.35 * T:
            return None
        yari += [seviye] * n
        seviye ^= 1
    if len(yari) % 2:
        yari.append(0)
    bit = []
    for i in range(0, len(yari), 2):
        p = yari[i:i + 2]
        if p == [1, 0]:
            bit.append(1)
        elif p == [0, 1]:
            bit.append(0)
        else:
            return None
    return bit


def analiz(t):
    fr = cerceveler(t)
    if not fr:
        return {"tur": "bos"}
    c = fr[0]
    if len(c) % 2 == 1:
        c = c + [0]
    c = c[:-1] if c[-1] >= cerceve_esigi(t) else c  # son boşluğu at
    isik, bos = c[0::2], c[1::2]
    birim = min(statistics.median(isik), statistics.median(bos) if bos else 1e9)
    bas = None
    if len(c) > 4 and c[0] > 2.5 * birim:  # ışığı uzunsa başlık; değilse ilk bit
        bas = (round(c[0], -1), round(c[1], -1))
        govde = c[2:]
    else:
        govde = c
    gi, gb = govde[0::2], govde[1::2]
    sonuc = {"bas": bas, "cerceve": len(fr), "n": len(c)}
    ki, kb = iki_kume(gi), iki_kume(gb[:-1] if len(gb) > 1 else gb)
    # PD: ışıklar tek küme, boşluklar ikiye ayrılır
    if ki and not ki[2] and kb and kb[2]:
        esik = (kb[0] + kb[1]) / 2
        bits = [1 if x >= esik else 0 for x in gb[:len(gi) - 1]] if len(gb) >= len(gi) else [1 if x >= esik else 0 for x in gb]
        sonuc.update(tur="PD", isik=round(ki[0], -1), b0=round(kb[0], -1), b1=round(kb[1], -1), bits=bits)
        return sonuc
    if kb and not kb[2] and ki and ki[2]:
        esik = (ki[0] + ki[1]) / 2
        bits = [1 if x >= esik else 0 for x in gi]
        sonuc.update(tur="PW", bos=round(kb[0], -1), i0=round(ki[0], -1), i1=round(ki[1], -1), bits=bits)
        return sonuc
    govde_bp = [x for x in govde if x > 0]
    T = min(govde_bp) if govde_bp else 0
    for adayT in ((T, T * 0.9, T * 1.1) if T else ()):
        b = bifaz(govde_bp, adayT)
        if b:
            sonuc.update(tur="BP", T=round(adayT, -1), bits=b)
            return sonuc
    # çok seviyeli boşluk: ışıklar sabit, boşluklar eşit aralıklı 3-4 seviye -> sembol başına 2 bit
    if ki and not ki[2] and len(gb) > 4:
        seviye = _seviyeler(gb[:-1] if len(gb) > len(gi) - 1 else gb)
        if seviye and len(seviye) in (3, 4):
            adim = [b - a for a, b in zip(seviye, seviye[1:])]
            if max(adim) < 1.3 * min(adim):
                bits = []
                for x in gb[:len(gi) - 1]:
                    k = min(range(len(seviye)), key=lambda j: abs(x - seviye[j]))
                    bits += [k & 1, k >> 1 & 1]
                sonuc.update(tur="PD4", isik=round(ki[0], -1), b0=round(seviye[0], -1), b1=round(adim[0], -1),
                             bits=bits)
                return sonuc
    sonuc.update(tur="?", ornek=[round(x, -1) for x in c[:12]])
    return sonuc


def _seviyeler(v, ayrim=150):
    """sıralı değerleri aralarında `ayrim`'dan büyük boşluk olan kümelere ayırır; küme ortalamaları"""
    v = sorted(x for x in v if x > 0)
    if not v:
        return None
    kume, out = [v[0]], []
    for x in v[1:]:
        if x - kume[-1] > ayrim:
            out.append(statistics.mean(kume))
            kume = [x]
        else:
            kume.append(x)
    out.append(statistics.mean(kume))
    return out if len(out) <= 6 else None


def deger(bits, lsb=True):
    b = bits if lsb else bits[::-1]
    return sum(v << i for i, v in enumerate(b))
