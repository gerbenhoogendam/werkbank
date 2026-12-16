# Maakt Plons (archiveren: de mail zakt in het water), Poef (een mail verdwijnt uit de lijst) en Kaart (een contact
# bewaard: plons en een zacht belletje) in macOS/Sounds. Zelf gesynthetiseerd, 44,1 kHz mono 16 bit.
# Draaien: python3 Scripts/maak-watergeluiden.py   (numpy nodig)
import numpy as np, wave, os
R = 44100
UIT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "macOS", "Sounds")
rng = np.random.default_rng(11)
INSLAG = 0.12   # zoveel seconden na het begin raakt de kaart het water (MailSounds.splashHit)

def t(d): return np.arange(int(R * d)) / R
def ruis(d, laag, hoog):
    n = int(R * d); s = np.fft.rfft(rng.standard_normal(n)); f = np.fft.rfftfreq(n, 1 / R)
    s[(f < laag) | (f > hoog)] = 0
    y = np.fft.irfft(s, n); return y / np.max(np.abs(y))
def glij(f0, f1, d, verval, bocht=1.0):
    x = t(d); f = f0 + (f1 - f0) * (1 - np.exp(-x * bocht * 30)) if bocht else f0 * (f1 / f0) ** (x / d)
    return np.sin(2 * np.pi * np.cumsum(f) / R) * np.exp(-x * verval) * np.minimum(1, x / 0.003)
def toon(f, d, verval):
    x = t(d); return (np.sin(2 * np.pi * f * x) + 0.18 * np.sin(4 * np.pi * f * x)) * np.exp(-x * verval) * np.minimum(1, x / 0.004)
def mix(d, *delen):
    y = np.zeros(int(R * d))
    for start, deel, sterkte in delen:
        i = int(R * start); deel = deel[: len(y) - i]; y[i:i + len(deel)] += deel * sterkte
    return y
def bewaar(naam, y, piek):
    y = y * np.minimum(1, (len(y) - np.arange(len(y))) / (R * 0.04))
    y = y / np.max(np.abs(y)) * piek
    with wave.open(os.path.join(UIT, naam + ".wav"), "w") as w:
        w.setnchannels(1); w.setsampwidth(2); w.setframerate(R); w.writeframes((y * 32767).astype("<i2").tobytes())

def druppel(f0, f1, d=0.12):   # een bel die omhoog piept: het geluid van water
    return glij(f0, f1, d, 38, 1.0)

def plons():
    # lucht die opzij gaat, een doffe klop op het water, de bloep omhoog en een paar belletjes
    aanloop = ruis(INSLAG, 300, 2500) * np.linspace(0, 1, int(R * INSLAG)) ** 2
    klop = ruis(0.06, 60, 500) * np.exp(-t(0.06) * 70)
    spat = ruis(0.35, 1200, 7000) * np.exp(-t(0.35) * 14)
    return mix(0.95, (0, aanloop, 0.12), (INSLAG, klop, 0.7), (INSLAG, druppel(180, 520, 0.16), 1.0),
               (INSLAG + 0.01, spat, 0.22), (INSLAG + 0.17, druppel(520, 1100, 0.07), 0.35),
               (INSLAG + 0.29, druppel(700, 1500, 0.06), 0.22), (INSLAG + 0.38, druppel(600, 1300, 0.05), 0.14))

def poef():
    # een zacht wolkje: lucht die kort opbolt en weg is, met een lage zucht eronder
    d = 0.32; x = t(d)
    wolk = ruis(d, 250, 3200) * np.exp(-x * 13) * np.minimum(1, x / 0.012)
    zucht = glij(220, 120, d, 16, 0)
    return mix(0.4, (0, wolk, 1.0), (0, zucht, 0.25))

def kaart():
    # de plons, en daarna twee zachte tonen omhoog: bewaard
    return mix(1.3, (0, plons(), 1.0), (INSLAG + 0.3, toon(1046.5, 0.5, 8), 0.28), (INSLAG + 0.42, toon(1568, 0.7, 6), 0.24))

bewaar("Plons", plons(), 0.5)
bewaar("Poef", poef(), 0.32)
bewaar("Kaart", kaart(), 0.5)
print("klaar")
