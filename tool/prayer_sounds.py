"""Makes the other built-in adhan sounds, in the style of qanun_hijaz.mp3 (made by qanun_sound.py): short phrases for
qanun, oud and nay in several maqams. Synthesised here, so nobody's recording is used. Needs numpy and ffmpeg.
Run: python3 tool/prayer_sounds.py [name ...]"""
import subprocess, sys, tempfile, os, wave
from concurrent.futures import ProcessPoolExecutor
import numpy as np

SR = 44100
OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', 'assets', 'sounds')
hz = lambda m: 440 * 2 ** ((m - 69) / 12)  # m may lie between two semitones: the maqams' quarter tones


def string(rng, f, secs, soft, ring, pick):
    """One plucked string: a burst of noise going round a delay line that dulls it a little each time."""
    n = SR / f - .5
    whole = int(n)
    frac = n - whole
    size = int(secs * SR)
    out = np.zeros(size + whole + 2)
    burst = rng.uniform(-1, 1, whole + 1)
    for _ in range(soft):
        burst = (burst + np.roll(burst, 1)) / 2
    burst = burst - np.roll(burst, max(1, int(whole * pick)))
    out[: whole + 1] = burst - burst.mean()
    loss = .5 ** (1 / (f * ring))
    i = whole + 1
    while i < size:
        j = min(i + whole - 1, size)
        k = np.arange(i, j)
        a, b, c = out[k - whole], out[k - whole - 1], out[np.maximum(k - whole - 2, 0)]
        out[k] = loss * .5 * ((1 - frac) * a + frac * b + (1 - frac) * b + frac * c)
        i = j
    return out[:size]


def qanun(rng, m, secs, vel):
    f = hz(m)
    s = sum(string(rng, f * 2 ** (c / 1200), secs, int(3 - 2 * (.5 + .5 * vel)), 1.15 if f > 200 else 2.2, .13) for c in (-2.5, 0, 3.0))
    return s / np.abs(s).max() * vel * np.minimum(1, np.linspace(1, 0, s.size) * 6)


def oud(rng, m, secs, vel):
    """Two gut strings a hair apart, plucked nearer the middle, over a round wooden body."""
    f = hz(m)
    s = sum(string(rng, f * 2 ** (c / 1200), secs, 5, .62, .24) for c in (-1.5, 1.5))
    t = np.arange(s.size) / SR
    s = s / np.abs(s).max() + .10 * np.sin(2 * np.pi * 105 * t) * np.exp(-t * 26)
    return s / np.abs(s).max() * vel * np.minimum(1, np.linspace(1, 0, s.size) * 6)


def nay(rng, m, secs, vel, was=None):
    """A reed flute: few overtones, breath around the note, a slide into it and a slow vibrato."""
    n = int(secs * SR)
    t = np.arange(n) / SR
    bend = ((was if was is not None else m - .6) - m) * np.exp(-t / .035)
    vib = .13 * np.clip((t - .28) / .5, 0, 1) * np.sin(2 * np.pi * 5.1 * t)
    ph = 2 * np.pi * np.cumsum(hz(m + bend + vib)) / SR
    env = np.minimum(1, t / .07) * np.minimum(1, (secs - t) / .12).clip(0)
    env = env * (.86 + .14 * np.sin(2 * np.pi * .9 * t))
    tone = np.sin(ph) + .42 * np.sin(2 * ph + .4) + .2 * np.sin(3 * ph + 1) + .06 * np.sin(4 * ph)
    air = rng.normal(0, 1, n)
    f = np.fft.rfftfreq(n, 1 / SR)
    c = hz(m)
    air = np.fft.irfft(np.fft.rfft(air) * np.exp(-((f - 1.6 * c) / (.9 * c)) ** 2), n)
    air /= np.abs(air).max()
    return (tone / 1.6 + .13 * air * (1 + 2 * np.exp(-t / .05))) * env * vel


class Score:
    def __init__(self, voice, scale):
        self.voice, self.scale, self.t, self.notes = voice, scale, .1, []

    def n(self, name):  # 'c5' = the scale's step c, an octave number after it
        return self.scale[name[:-1]] + 12 * (int(name[-1]) - 4)

    def __call__(self, line, vel=.8):
        """'D4:.6 E4:.3~ -:.4': note, length; ~ is the fast repeated plucking; + under the next note, no time taken."""
        for w in line.split():
            name, d = w.split(':')
            tr, d = d.endswith('~'), float(d.rstrip('~'))
            if name == '-':
                self.t += d
                continue
            under, name = name[0] == '+', name.lstrip('+')
            m = self.n(name)
            if tr:
                k = max(3, int(d / .105))
                for i in range(k):
                    self.notes.append((self.t + i * .105, m, .75 * vel * (.45 + .55 * np.sin(np.pi * (i + .6) / k)), d))
            else:
                self.notes.append((self.t, m, vel * (.62 if under else 1), d))
            if not under:
                self.t += d


# steps above the tonic's octave, as MIDI numbers for octave 4 (q = a quarter tone flat)
HIJAZKAR = {'D': 62, 'Eb': 63, 'F#': 66, 'G': 67, 'A': 69, 'Bb': 70, 'C#': 73, 'd': 74, 'eb': 75}
HIJAZ = {'D': 62, 'Eb': 63, 'F#': 66, 'G': 67, 'A': 69, 'Bb': 70, 'c': 72, 'd': 74, 'eb': 75}
BAYATI = {'D': 62, 'Eq': 63.5, 'F': 65, 'G': 67, 'A': 69, 'Bb': 70, 'c': 72, 'd': 74}
RAST = {'C': 60, 'D': 62, 'Eq': 63.5, 'F': 65, 'G': 67, 'A': 69, 'Bq': 70.5, 'c': 72, 'd': 74}
NAHAWAND = {'C': 60, 'D': 62, 'Eb': 63, 'F': 65, 'G': 67, 'Ab': 68, 'B': 71, 'c': 72, 'd': 74, 'eb': 75}


def hijazkar():
    s = Score(qanun, HIJAZKAR)
    s('+D3:0 +A3:0 A4:.55 Bb4:.25 A4:.25 G4:.3 F#4:.6~ +G3:0 G4:.3 A4:.9')
    s('+A3:0 A4:.28 Bb4:.28 C#4:.42 d4:1.05~ eb4:.24 d4:.24 C#4:.5 +D3:0 d4:.95', .86)
    s('+G3:0 C#4:.24 Bb4:.24 A4:.5 Bb4:.22 A4:.22 G4:.22 F#4:.55 G4:.8~')
    s('+D3:0 A4:.26 G4:.26 F#4:.26 Eb4:.5 F#4:.6~ Eb4:.42 +D2:0 +A2:0 +D3:0 D4:3.2', .84)
    return s


def bayati():
    s = Score(qanun, BAYATI)
    s('+D3:0 +A3:0 D4:.7 Eq4:.35 F4:.35 G4:.9~ F4:.3 Eq4:.3 +D3:0 D4:1.0')
    s('+G3:0 F4:.3 G4:.3 A4:.7 Bb4:.28 A4:.28 G4:1.0~ F4:.28 G4:.28 A4:.8', .84)
    s('+D3:0 c4:.5 Bb4:.25 A4:.25 G4:.5 A4:.24 G4:.24 F4:.24 Eq4:.6 F4:.7~')
    s('+G3:0 G4:.3 F4:.3 Eq4:.5 +D2:0 +A2:0 +D3:0 D4:3.2', .84)
    return s


def rast():
    s = Score(qanun, RAST)
    s('+C3:0 +G3:0 C4:.6 D4:.3 Eq4:.6 F4:.3 G4:1.0~ F4:.3 Eq4:.3 D4:.5')
    s('+G3:0 G4:.5 A4:.28 Bq4:.28 c4:.95 d4:.24 c4:.24 Bq4:.3 A4:.3 G4:1.0~', .86)
    s('+F3:0 A4:.28 G4:.28 F4:.28 Eq4:.6 +G3:0 F4:.28 Eq4:.28 D4:.7~')
    s('+G2:0 Eq4:.35 D4:.45 +C2:0 +G2:0 +C3:0 C4:3.2', .86)
    return s


def nahawand():
    s = Score(qanun, NAHAWAND)
    s('+C3:0 +G3:0 G4:.8 Ab4:.3 G4:.3 F4:.3 Eb4:.9~ F4:.3 G4:.8')
    s('+Ab3:0 c4:.5 B4:.28 c4:.28 d4:.4 eb4:.9~ d4:.28 c4:.28 B4:.5 +G3:0 c4:.9', .84)
    s('+F3:0 Ab4:.5 G4:.25 F4:.25 Eb4:.6 +G3:0 F4:.28 Eb4:.28 D4:.8~')
    s('+G2:0 Eb4:.35 D4:.45 +C2:0 +G2:0 +C3:0 C4:3.2', .84)
    return s


def oud_hijaz():
    s = Score(oud, HIJAZ)
    s('+D2:0 D3:.75 A2:.4 D3:.4 Eb3:.4 F#3:.75 G3:.35 A3:1.0')
    s('+A2:0 Bb3:.3 A3:.3 G3:.35 F#3:.9~ G3:.3 F#3:.3 Eb3:.45 +D2:0 D3:1.0', .86)
    s('+G2:0 G3:.3 A3:.3 Bb3:.3 c3:.4 d3:1.0~ c3:.3 Bb3:.3 A3:.75', .88)
    s('+D2:0 G3:.3 F#3:.3 Eb3:.55 F#3:.35 Eb3:.45 +A1:0 +D2:0 D3:2.8', .9)
    return s


def nay_hijaz():
    s = Score(nay, HIJAZ)
    s('A4:1.7 Bb4:.3 A4:.35 G4:.4 F#4:1.3 -:.25', .75)
    s('G4:.35 A4:.45 Bb4:.35 c4:.4 d4:1.9 c4:.3 Bb4:.35 A4:1.2 -:.3', .82)
    s('G4:.35 F#4:.55 G4:.3 F#4:.3 Eb4:.7 F#4:.4 Eb4:.45 D4:3.0', .76)
    return s


PIECES = {'qanun_hijazkar': (hijazkar, 'Qanun, maqam Hijaz Kar'), 'qanun_bayati': (bayati, 'Qanun, maqam Bayati'), 'qanun_rast': (rast, 'Qanun, maqam Rast'),
          'qanun_nahawand': (nahawand, 'Qanun, maqam Nahawand'), 'oud_hijaz': (oud_hijaz, 'Oud, maqam Hijaz'), 'nay_hijaz': (nay_hijaz, 'Nay, maqam Hijaz')}


def make(name):
    piece, title = PIECES[name]
    rng = np.random.default_rng(sum(map(ord, name)))
    s = piece()
    wind = s.voice is nay
    mix = np.zeros(int((s.t + 1.2) * SR))
    was = None
    for at, m, vel, d in s.notes:
        x = nay(rng, m, d + .04, vel, was) if wind else s.voice(rng, m, 4.2 if at > s.t - 4 else 3.2, float(np.clip(vel, .1, 1)))
        was = m
        i = int(at * SR)
        x = x[: mix.size - i]
        mix[i: i + x.size] += x * (.75 if hz(m) < 200 and s.voice is qanun else 1)
    if wind:  # a soft low D under the flute, as a second player holds it
        t = np.arange(mix.size) / SR
        env = np.minimum(1, t / 1.5) * np.minimum(1, (t[-1] - t) / 2.2)
        mix += .13 * env * (np.sin(2 * np.pi * hz(50) * t) + .4 * np.sin(2 * np.pi * hz(57) * t) + .3 * np.sin(4 * np.pi * hz(50) * t))
    # a courtyard: longer for the flute
    ln = int((2.0 if wind else 1.3) * SR)
    tail = np.convolve(rng.normal(0, 1, ln) * np.exp(-np.linspace(0, 7, ln)), np.ones(12) / 12, 'same')
    size = mix.size + tail.size
    wet = np.fft.irfft(np.fft.rfft(mix, size) * np.fft.rfft(tail, size), size)[: mix.size]
    mix = mix / np.abs(mix).max() + (.34 if wind else .20) * wet / np.abs(wet).max()
    mix = np.tanh((1.1 if wind else 1.5) * mix / np.abs(mix).max())
    end = int(.9 * SR)
    mix[-end:] *= np.linspace(1, 0, end) ** 2
    mix *= .89 / np.abs(mix).max()
    with tempfile.TemporaryDirectory() as d:
        tmp = os.path.join(d, 'a.wav')
        with wave.open(tmp, 'wb') as w:
            w.setnchannels(1), w.setsampwidth(2), w.setframerate(SR)
            w.writeframes((mix * 32767).astype('<i2').tobytes())
        subprocess.run(['ffmpeg', '-y', '-loglevel', 'error', '-i', tmp, '-c:a', 'libmp3lame', '-b:a', '112k', '-metadata', f'title={title}', os.path.join(OUT, f'{name}.mp3')], check=True)
    return f'{name}: {mix.size / SR:.1f} s, rms {np.sqrt((mix ** 2).mean()):.3f}'


if __name__ == '__main__':
    with ProcessPoolExecutor() as pool:
        print('\n'.join(pool.map(make, sys.argv[1:] or PIECES)))
