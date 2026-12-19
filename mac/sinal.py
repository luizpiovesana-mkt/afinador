# Gera batidas sintéticas em 16 canais para o teste automático
import math, random, struct, wave
SR = 48000; random.seed(1)
def grava(nome, ev, dur):
    n = int(SR * dur); x = [[random.gauss(0, .0006) for _ in range(n)] for _ in range(16)]
    for t0, c, f, a in ev:
        o = int(SR * t0)
        for i in range(int(SR * .8)):
            t = i / SR; x[c][o + i] += a * (math.exp(-t * 7) * math.sin(6.28318 * f * t) + random.gauss(0, .3) * math.exp(-t * 150))
    w = wave.open(nome, 'wb'); w.setnchannels(16); w.setsampwidth(2); w.setframerate(SR)
    w.writeframes(b''.join(struct.pack('<16h', *(int(max(-1, min(1, x[c][i])) * 32767) for c in range(16))) for i in range(n))); w.close()
grava('aprender.wav', [e for i, c in enumerate([1, 2, 3, 0, 8, 7]) for e in ((.3 + i, c, 120, .4), (.3 + i, 5, 120, .1))], 6.5)
grava('parafusos.wav', [e for i, f in enumerate([196, 190, 203, 199, 178, 197]) for e in ((.3 + i * 1.1, 1, f, .12), (.3 + i * 1.1, 11, 245, .5))], 7.2)
