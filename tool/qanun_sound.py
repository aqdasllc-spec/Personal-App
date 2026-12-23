"""Makes assets/sounds/qanun_hijaz.mp3: a short phrase for a qanun (plucked zither) in maqam Hijaz on D.
Synthesised here (Karplus-Strong strings), so nobody else's recording is used. Needs numpy and ffmpeg."""
import subprocess, sys, wave
import numpy as np

SR = 44100
rng = np.random.default_rng(7)
# Hijaz on D: D Eb F# G, then A Bb C D
F = {n: 440 * 2 ** ((m - 69) / 12) for n, m in
     {"D2": 38, "A2": 45, "D3": 50, "G3": 55, "A3": 57, "C4": 60, "D4": 62, "Eb4": 63, "F#4": 66, "G4": 67, "A4": 69, "Bb4": 70, "C5": 72, "D5": 74, "Eb5": 75, "F#5": 78}.items()}


def string(f, secs, bright):
    """One plucked string: a burst of noise going round a delay line that dulls it a little each time."""
    n = SR / f - .5
    whole = int(n)
    frac = n - whole
    size = int(secs * SR)
    out = np.zeros(size + whole + 2)
    burst = rng.uniform(-1, 1, whole + 1)
    for _ in range(int(3 - 2 * bright)):  # a softer pluck has less treble
        burst = (burst + np.roll(burst, 1)) / 2
    pick = max(1, int(whole * .13))  # plucked near the bridge, as a qanun is
    burst = burst - np.roll(burst, pick)
    out[: whole + 1] = burst - burst.mean()
    loss = .5 ** (1 / (f * (1.15 if f > 200 else 2.2)))
    i = whole + 1
    while i < size:
        j = min(i + whole - 1, size)
        k = np.arange(i, j)
        a, b, c = out[k - whole], out[k - whole - 1], out[np.maximum(k - whole - 2, 0)]
        x = (1 - frac) * a + frac * b
        y = (1 - frac) * b + frac * c
        out[k] = loss * (.5 * x + .5 * y)
        i = j
    return out[:size]


def pluck(f, secs=3.2, vel=1.0):
    """A qanun note is three strings, never quite in tune with each other."""
    s = sum(string(f * 2 ** (c / 1200), secs, .5 + .5 * vel) for c in (-2.5, 0, 3.0)) / 3
    s /= np.abs(s).max()
    return s * vel * np.minimum(1, np.linspace(1, 0, s.size) * 6)


notes = []  # (start, note, loudness)
t = .1


def play(name, dur, vel=.8):
    global t
    notes.append((t, name, vel))
    t += dur


def trem(name, dur, vel=.6, rate=.105):
    """The fast repeated plucking the instrument is known for, swelling and fading."""
    global t
    n = max(3, int(dur / rate))
    for i in range(n):
        notes.append((t + i * rate, name, vel * (.45 + .55 * np.sin(np.pi * (i + .6) / n))))
    t += dur


# rises from D through the Hijaz steps (Eb - F#), rests on G and A, climbs to the high D and comes home
notes += [(t, "D3", .7), (t + .02, "A3", .45)]
for x, d in [("D4", .62), ("Eb4", .3), ("F#4", .3), ("G4", .62)]: play(x, d)
trem("F#4", .75); play("Eb4", .3); play("D4", 1.15, .9)
notes += [(t, "G3", .55), (t + .02, "D3", .5)]
for x, d in [("F#4", .3), ("G4", .3), ("A4", .75)]: play(x, d)
play("Bb4", .22); play("A4", .22); play("G4", .3); trem("A4", 1.2); 
notes += [(t, "A2", .5), (t + .02, "A3", .5)]
for x, d in [("A4", .28), ("Bb4", .28), ("C5", .28), ("D5", .9)]: play(x, d, .88)
trem("D5", 1.1, .65)
notes += [(t, "D3", .55)]
for x, d in [("C5", .24), ("Bb4", .24), ("A4", .5), ("G4", .24), ("A4", .24), ("G4", .24), ("F#4", .55)]: play(x, d, .8)
notes += [(t, "G3", .5)]
for x, d in [("G4", .28), ("F#4", .28), ("Eb4", .28)]: play(x, d, .78)
trem("F#4", .7); play("Eb4", .45, .7)
notes += [(t, "D2", .75), (t + .05, "A2", .55), (t + .10, "D3", .6), (t + .15, "A3", .5)]
t += .2
play("D4", 3.4, .95)

mix = np.zeros(int((t + 1.2) * SR))
cache = {}
for at, name, vel in notes:
    s = pluck(F[name], 3.2 if at < t - 4 else 4.2, float(np.clip(vel, .1, 1)))
    i = int(at * SR)
    s = s[: mix.size - i]
    mix[i: i + s.size] += s * (.75 if F[name] < 200 else 1)
# a small courtyard: a few early echoes and a soft tail
tail = rng.normal(0, 1, int(1.3 * SR)) * np.exp(-np.linspace(0, 7, int(1.3 * SR)))
tail = np.convolve(tail, np.ones(12) / 12, "same")
size = mix.size + tail.size
wet = np.fft.irfft(np.fft.rfft(mix, size) * np.fft.rfft(tail, size), size)[: mix.size]
wet /= np.abs(wet).max()
mix = mix / np.abs(mix).max() + .20 * wet
mix = np.tanh(1.5 * mix / np.abs(mix).max())
end = int(.9 * SR)
mix[-end:] *= np.linspace(1, 0, end) ** 2
mix *= .89 / np.abs(mix).max()
tmp = sys.argv[1] if len(sys.argv) > 1 else "/tmp/qanun.wav"
with wave.open(tmp, "wb") as w:
    w.setnchannels(1); w.setsampwidth(2); w.setframerate(SR)
    w.writeframes((mix * 32767).astype("<i2").tobytes())
subprocess.run(["ffmpeg", "-y", "-loglevel", "error", "-i", tmp, "-c:a", "libmp3lame", "-b:a", "128k", "-metadata", "title=Qanun, maqam Hijaz", "assets/sounds/qanun_hijaz.mp3"], check=True)
print(f"{mix.size / SR:.1f} s, rms {np.sqrt((mix**2).mean()):.3f}")
