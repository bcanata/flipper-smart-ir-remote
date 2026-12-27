"""IRDB okuma ve tuş adı kanonikleştirme (analiz ve üretici ortak kullanır)."""
import os
import re

KANON = {
    "power": ["power", "pwr", "power_toggle", "on_off", "onoff", "power_on_off", "standby", "power_onoff"],
    "power_on": ["power_on", "pwr_on", "on", "discrete_on"],
    "power_off": ["power_off", "pwr_off", "off", "discrete_off"],
    "mute": ["mute", "muting", "mute_toggle", "sound_off"],
    "vol_up": ["vol_up", "volup", "vol+", "volume_up", "vol_plus", "volume+", "v+", "vol_inc"],
    "vol_dn": ["vol_dn", "voldn", "vol-", "vol_down", "voldown", "volume_down", "vol_minus", "volume-", "v-", "vol_dec"],
    "ch_next": ["ch_next", "ch+", "ch_up", "chup", "channel_up", "prog+", "p+", "ch_plus", "pg+", "channel+"],
    "ch_prev": ["ch_prev", "ch-", "ch_dn", "ch_down", "chdn", "channel_down", "prog-", "p-", "ch_minus", "pg-", "channel-"],
    "up": ["up", "arrow_up", "cursor_up", "nav_up"],
    "down": ["down", "arrow_down", "cursor_down", "nav_down", "dn"],
    "left": ["left", "arrow_left", "cursor_left", "nav_left"],
    "right": ["right", "arrow_right", "cursor_right", "nav_right"],
    "ok": ["ok", "enter", "select", "center", "confirm"],
    "menu": ["menu", "setup", "settings"],
    "back": ["back", "return", "ret", "previous", "prev"],
    "exit": ["exit", "quit"],
    "home": ["home", "smart", "smart_home", "smart_hub", "hub"],
    "source": ["source", "input", "src", "av", "tv_av", "av_tv", "input_select", "inputs", "tv/av"],
    "info": ["info", "display", "disp", "osd"],
    "guide": ["guide", "epg"],
    "text": ["text", "txt", "teletext", "ttx"],
    "sleep": ["sleep", "timer"],
    "play": ["play"],
    "pause": ["pause"],
    "stop": ["stop"],
    "rewind": ["rewind", "rew", "rw"],
    "forward": ["forward", "ffwd", "ff", "fast_forward", "fwd"],
    "red": ["red"], "green": ["green"], "yellow": ["yellow"], "blue": ["blue"],
    "netflix": ["netflix"], "youtube": ["youtube", "yt"],
}
for i in range(10):
    KANON[str(i)] = [str(i), f"num_{i}", f"num{i}", f"key_{i}", f"digit_{i}", f"btn_{i}"]
_ESLE = {v: k for k, vs in KANON.items() for v in vs}

# Flipper'ın standart Infrared uygulamasının tanıdığı adlar (kaydederken)
FLIPPER_AD = {"power": "Power", "mute": "Mute", "vol_up": "Vol_up", "vol_dn": "Vol_dn",
              "ch_next": "Ch_next", "ch_prev": "Ch_prev", "ok": "Ok", "up": "Up", "down": "Down",
              "left": "Left", "right": "Right", "menu": "Menu", "back": "Back", "exit": "Exit",
              "home": "Home", "source": "Source", "info": "Info", "guide": "Guide", "text": "Text",
              "sleep": "Sleep", "play": "Play", "pause": "Pause", "stop": "Stop", "rewind": "Rewind",
              "forward": "Forward", "red": "Red", "green": "Green", "yellow": "Yellow", "blue": "Blue",
              "netflix": "Netflix", "youtube": "Youtube", "power_on": "Power_on", "power_off": "Power_off"}
for i in range(10):
    FLIPPER_AD[str(i)] = str(i)


def kanonik(ad):
    a = ad.strip().lower().replace(" ", "_")
    a = re.sub(r"_+", "_", a).strip("_")
    return _ESLE.get(a)  # None = bilinmiyor / Unknown


# --- isitici / vantilator / elektrikli somine: tuslar TV'dekilerden farkli, ayri sozluk ---
# Ad (en cok 11 karakter) -> yazimlar; karsilastirma bosluk, "_" ve "/" atilarak yapilir, sondaki +/- korunur.
KANON_ISI = {
    "Power": "power pwr powertoggle onoff poweronoff infrpwr heateronoff fanpower powerbutton pwrtoggle",
    "Swing": "oscillate oscillation osc oscilate oscilation oscillating oscillator rotate rotation swing turn spin swivel pan swingonoff osconoff "
             "horizontal oscillatehorizontal horizontaloscillation oschoriz oscx swinghorizontal",
    "Timer": "timer time timehr settimer timertoggle timerset offtimer timeroff sleeptimer firetimer hour hours",
    "Speed": "speed fanspeed fan wind windspeed speedtoggle speedcontrol speedcycle spd strength airflow",
    "Speed_up": "speedup speed+ fanup fan+ fanspeedup fanspeed+ faster windup wind+ speedplus fanplus increasefanspeed fanpower+ strengthup",
    "Speed_dn": "speeddown speeddn speeddwn decreasefanspeed fanpower- strengthdown speed- fandown fandn fan- fanspeeddown fanspeeddn fanspeed- slower winddown wind- speedminus "
                "fanminus",
    "Mode": "mode modes modus modekey fanmode windmode windtype",
    "Temp": "temp temperature settemp tempset set",
    "Temp_up": "temp+ tempup temperatureup temperature+ tempatureup heatup heat+ up+ tempplus tempinc",
    "Temp_dn": "temp- tempdown tempdn tempdwn temperaturedown temperature- tempaturedown heatdown heat- down- tempminus tempdec",
    "Heat": "heat heater heattoggle heatlevel fireheat",
    "High_low": "highlow hilo lohi lohigh lowhigh pwrleveltoggle",
    "Low": "low lo speedlow speed1 1speed fanlow lowspeed",
    "Medium": "medium med mid speedmed speedmedium speedmid speed2 fanmedium fanmed mediumspeed",
    "High": "high hi speedhigh speedhi maxhi max speed3 fanhigh highspeed turbo",
    "Cool": "cool cooling cold coolmode",
    "Eco": "eco ecomode ecotoggle",
    "Auto": "auto automode smart",
    "Night": "night nightmode sleep sleepmode",
    "Natural": "natural breeze naturalwind naturalbreeze",
    "Swing_v": "vertical oscillatevertical verticaloscillation swingvertical updown oscy oscvert swingv",
    "Wide": "wide", "Narrow": "narrow",
    "Ionizer": "ion ionizer ioniser anion ionic",
    "Humidify": "humidify humidifier mist humidity",
    "Flame": "flame fire flametoggle firetoggle fireflame flameonoff flamecontrol flameeffect",
    "Flame_color": "flamecolor colorflame colour color flametype",
    "Flame_speed": "flamespeed",
    "Bright": "brightness flamebrightness dimmer dim",
    "Light": "light lights led lamp lighttoggle lightonoff lightpower",
    "Display": "display info screen",
    "Mute": "mute sound beep",
    "Lock": "lock childlock",
    "Unit": "fc cf farcel unitstoggle unit",
    "Power_on": "poweron on pwron fireon",
    "Power_off": "poweroff off pwroff fireoff",
    "Timer_up": "timerup timer+ timeup time+ timerplus",
    "Timer_dn": "timerdown timerdn timerdwn timer- timedown time- timerminus",
    "Up": "up", "Down": "down dn", "Left": "left", "Right": "right", "Ok": "ok enter confirm select",
    "Plus": "plus +", "Minus": "minus -", "Menu": "menu settings",
}
_ESLE_ISI = {v: k for k, vs in KANON_ISI.items() for v in vs.split()}
assert all(len(k) <= 11 for k in KANON_ISI) and sum(len(v.split()) for v in KANON_ISI.values()) == len(_ESLE_ISI)


def kanonik_isi(ad):
    a = re.sub(r"[ _/.]+", "", re.sub(r"\[.*?\]", "", ad).strip().lower().removeprefix("lasko_"))
    a = re.sub(r"(?<=[a-z0-9])-(?=[a-z0-9])", "", a)  # "fan-speed" -> fanspeed; sondaki "-" kalir
    if a in _ESLE_ISI:
        return _ESLE_ISI[a]
    # sozlukte yoksa kendi adi (1500W, 3HR ...): bu kumandalarda cihaza ozel tus cok
    a = re.sub(r"[^A-Za-z0-9+-]+", "_", re.sub(r"[\[({].*", "", ad)).strip("_")[:11]
    return a[:1].upper() + a[1:] if re.search(r"[A-Za-z0-9]", a) and a.lower() != "unknown" else None


def _parse(path):
    out = []
    try:
        txt = open(path, encoding="utf-8", errors="replace").read()
    except OSError:
        return out
    for b in re.split(r"^#.*$", txt, flags=re.M):
        d = dict(re.findall(r"^(\w+):\s*(.*?)\s*$", b, re.M))
        if "name" not in d:
            continue
        if d.get("type") == "parsed" and d.get("protocol") and d.get("address") and d.get("command"):
            d["address"] = d["address"].upper()
            d["command"] = d["command"].upper()
            if HEX4.match(d["address"]) and HEX4.match(d["command"]):  # bozuk kayitlari atla
                out.append(d)
        elif d.get("type") == "raw" and d.get("data"):
            out.append(d)
    return out


HEX4 = re.compile(r"^[0-9A-F]{2}( [0-9A-F]{2}){3}$")
TV_YOL = re.compile(r"(^|[/_\- ])(tv|television|lcd|led|plasma)([/_\-. ]|$)", re.I)
DISLA = re.compile(r"strip|bulb|lamp|light|projector|beamer|fan|ac[_/ ]|air", re.I)


# kategori: (IRDB klasörleri, _Converted_ yol deseni, dışlama deseni)
KATEGORI = {
    "tv": (("TVs", "Universal_TV_Remotes"), TV_YOL, DISLA),
    "ses": (("SoundBars", "Audio_and_Video_Receivers", "Speakers", "CD_Players"),
            re.compile(r"(^|[/_\- ])(audio|amp|amplifier|receiver|avr|soundbar|speaker|hifi|hi-fi|cd|stereo)([/_\-. ]|$)", re.I),
            re.compile(r"strip|bulb|lamp|light|projector|beamer|fan|ac[_/ ]|air|dvd|vcr|tv|sat|cable|car", re.I)),
    "projeksiyon": (("Projectors",),
                    re.compile(r"(^|[/_\- ])(projector|projektor|beamer|lcd[-_ ]?projector)([/_\-. ]|$)", re.I),
                    re.compile(r"strip|bulb|lamp|light|fan|ac[_/ ]|air", re.I)),
    "uydu": (("Cable_Boxes", "DVB-T", "TV_Tuner", "Streaming_Devices"),
             re.compile(r"(^|[/_\- ])(sat|satellite|dvb|dvb-t|dvbt|dvb-s|cable|stb|set[-_ ]?top|receiver[-_ ]sat)([/_\-. ]|$)", re.I),
             re.compile(r"strip|bulb|lamp|light|projector|fan|ac[_/ ]|air|audio|amp", re.I)),
    "isitici": (("Heaters", "Fireplaces", "Fans"),
                re.compile(r"(^|[/_\- ])(fans?|heaters?|fireplaces?)([/_\-. ]|$)", re.I),
                re.compile(r"strip|bulb|projector|beamer|tv", re.I)),
}


def oku_tum(kok, kategori="tv"):
    """Kategorinin IRDB klasörleri + _Converted_ içindeki eşleşen dosyalar."""
    klasorler, yol_deseni, disla = KATEGORI[kategori]
    secili = []
    for alt in klasorler:
        for dp, _, fs in os.walk(os.path.join(kok, alt)):
            secili += [os.path.join(dp, f) for f in fs if f.endswith(".ir")]
    for dp, _, fs in os.walk(os.path.join(kok, "_Converted_")):
        for f in fs:
            p = os.path.join(dp, f)
            rel = os.path.relpath(p, kok)
            if f.endswith(".ir") and yol_deseni.search(rel) and not disla.search(rel):
                secili.append(p)
    if kategori == "tv":  # eski davranis: TV klasorlerinde de disla (tv.uir ayni kalsin)
        secili = [p for p in secili if not disla.search(os.path.relpath(p, kok))]
    return {os.path.relpath(p, kok): _parse(p) for p in sorted(secili)}
