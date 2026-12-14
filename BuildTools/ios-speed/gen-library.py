# gen-library.py <music-dir> : the speed check's test library (never anyone's real music).
# About 48 artists and 160 albums of six 4-second songs, with folder covers at real-world sizes
# (1400-3000 px JPEGs, busy so they decode like real scans). Made once, then kept in the cache folder.
# From the 12-10 iPhone performance audit's rig. Needs ffmpeg.
import os, sys, subprocess, random
from concurrent.futures import ThreadPoolExecutor

out = sys.argv[1]
random.seed(7)
words = "Amber Static Harbor Velvet Lantern Paper Glass Orchid Signal Meadow Copper Hollow Neon River Quiet Winter Satellite Echo Marble Saffron".split()
artists = [f"{random.choice(words)} {random.choice(words)}s" if i % 3 else f"The {random.choice(words)} {random.choice(words)}" for i in range(48)]
artists = list(dict.fromkeys(artists))
jobs = []
n = 0
for ai, a in enumerate(artists):
    k = 1 + (ai % 7) if ai % 5 else 6   # 1..7 albums each
    for j in range(k):
        if n >= 160:
            break
        n += 1
        alb = f"{random.choice(words)} {random.choice(words)} {n:03d}"
        d = os.path.join(out, a, alb)
        os.makedirs(d, exist_ok=True)
        size = random.choice([1400, 1600, 2000, 3000, 3000])
        src = random.choice([f"mandelbrot=s={size}x{size}:start_scale={0.5 + random.random()}",
                             f"testsrc2=s={size}x{size}",
                             f"cellauto=s={size}x{size}:rule={random.choice([30, 90, 110, 150])}"])
        jobs.append(["ffmpeg", "-loglevel", "error", "-y", "-f", "lavfi", "-i", src, "-frames:v", "1", "-q:v", "2",
                     os.path.join(d, "cover.jpg")])
        for t in range(1, 7):
            jobs.append(["ffmpeg", "-loglevel", "error", "-y", "-f", "lavfi", "-i", f"sine=frequency={200 + t * 50 + n}:duration=4",
                         "-metadata", f"title=Song {t} of {alb}", "-metadata", f"artist={a}", "-metadata", f"album_artist={a}",
                         "-metadata", f"album={alb}", "-metadata", f"track={t}", "-metadata", f"date={1970 + n % 50}",
                         "-metadata", f"genre={random.choice(['Rock', 'Jazz', 'Soul', 'Electronic', 'Folk'])}",
                         "-b:a", "64k", os.path.join(d, f"{t:02d} Song {t}.mp3")])
with ThreadPoolExecutor(8) as ex:
    rc = list(ex.map(lambda c: subprocess.run(c).returncode, jobs))
failures = sum(1 for r in rc if r)
print(f"artists {len(artists)}, albums {n}, files {len(jobs)}, failures {failures}")
sys.exit(1 if failures else 0)
