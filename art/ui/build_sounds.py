"""
Elf v Beavers - UI sounds, synthesised (no samples): wood knock, coin clink, sleigh bells, thud.

Writes art/ui/export/Sfx_*.wav (asphalt input "ui").  Run: python3 art/ui/build_sounds.py
"""
import os, wave
import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))
EXPORT = os.path.join(HERE, "export")
SR = 44100
rng = np.random.default_rng(7)


def t(sec):
    return np.arange(int(SR * sec)) / SR


def env(x, attack, decay):
    tt = np.arange(len(x)) / SR
    a = np.clip(tt / max(attack, 1e-4), 0, 1)
    return x * a * np.exp(-tt / decay)


def tone(freq, sec, decay, attack=0.002, partials=((1, 1),)):
    tt = t(sec)
    x = sum(g * np.sin(2 * np.pi * freq * m * tt) for m, g in partials)
    return env(x, attack, decay)


def noise(sec):
    return rng.uniform(-1, 1, int(SR * sec))


def lowpass(x, cutoff):
    # one-pole low-pass
    a = np.exp(-2 * np.pi * cutoff / SR)
    y = np.zeros_like(x)
    acc = 0.0
    for i, v in enumerate(x):
        acc = (1 - a) * v + a * acc
        y[i] = acc
    return y


def bandpass(x, lo, hi):
    return lowpass(x, hi) - lowpass(x, lo)


def mix(*parts):
    n = max(len(p) for _, p in parts)
    out = np.zeros(n)
    for start, p in parts:
        s = int(start * SR)
        end = min(n, s + len(p))
        if end > s:
            out[s:end] += p[:end - s]
    return out


def save(name, x, gain=0.8):
    x = x / (np.max(np.abs(x)) + 1e-9) * gain
    pad = np.zeros(int(SR * 0.01))
    x = np.concatenate([x, pad])
    data = (x * 32767).astype(np.int16)
    with wave.open(os.path.join(EXPORT, name + ".wav"), "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(SR)
        w.writeframes(data.tobytes())
    print("[sfx]", name, f"{len(x) / SR:.2f}s")


BELL = ((1, 1), (2.76, .45), (5.4, .25), (8.9, .12))


def main():
    os.makedirs(EXPORT, exist_ok=True)
    # wood knock: a short resonant body + a click of filtered noise
    knock = mix((0, tone(420, .16, .035, partials=((1, 1), (2.3, .5), (3.9, .2)))), (0, env(bandpass(noise(.05), 900, 4000), .0005, .008) * .6))
    save("Sfx_Click", knock, .7)
    # soft hover tick
    save("Sfx_Hover", tone(1300, .05, .012, partials=((1, 1), (2, .3))), .35)
    # panel open: rising whoosh + two sleigh bells
    sweep = env(bandpass(noise(.3), 300, 2500), .08, .09)
    save("Sfx_Open", mix((0, sweep * .7), (.08, tone(1568, .5, .12, partials=BELL)), (.14, tone(2093, .5, .12, partials=BELL) * .7)), .7)
    # panel close: short falling whoosh
    save("Sfx_Close", env(bandpass(noise(.18), 200, 1500), .01, .05), .55)
    # coin clink (pitch varies in game with PlaybackSpeed)
    clink = mix((0, tone(2637, .35, .07, partials=((1, 1), (2.41, .5), (3.95, .25)))), (0, tone(3520, .25, .04) * .4))
    save("Sfx_Coin", clink, .6)
    # buy: two clinks and a bell
    save("Sfx_Buy", mix((0, clink), (.07, clink * .8), (.15, tone(1760, .7, .2, partials=BELL) * .9)), .75)
    # can't do that: low thud
    thud = mix((0, tone(110, .25, .06, partials=((1, 1), (1.5, .4)))), (0, env(lowpass(noise(.08), 400), .001, .02) * .8))
    save("Sfx_Error", thud, .8)
    # alert: three quick bells
    save("Sfx_Alert", mix(*[(i * .11, tone(f, .6, .15, partials=BELL)) for i, f in enumerate((1568, 2093, 2637))]), .7)
    # clock tick for the last seconds
    save("Sfx_Tick", mix((0, env(bandpass(noise(.04), 1500, 6000), .0005, .006)), (0, tone(1800, .04, .008) * .5)), .5)
    # reward: rising arpeggio of bells
    save("Sfx_Reward", mix(*[(i * .09, tone(f, .8, .25, partials=BELL)) for i, f in enumerate((1047, 1319, 1568, 2093))]), .75)


main()
