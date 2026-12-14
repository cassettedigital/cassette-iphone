# judge.py <run-dir> <budgets.json> : reads one ios-speed run (the probe's results and the servers' call logs) and
# holds it to the budgets. Prints one line per check and exits 1 when any budget is broken.
import json, os, sys, glob, statistics

run, budgets_path = sys.argv[1], sys.argv[2]
CONF = json.load(open(budgets_path))
B = CONF["budgets"]
# Known failures, each held by its check's name with the board card that fixes it, the way the website's
# scripts/ci/known-red.json holds tests: a held check reads HELD while it is no worse than "at", fails when
# it gets worse, and fails when it passes its budget again, until its line comes out in that change.
HELD = {h["check"]: h for h in CONF.get("held", [])}


def load(name):
    try:
        return json.load(open(os.path.join(run, name)))
    except Exception as e:
        return {"error": f"unreadable: {e}"}


def lines(name):
    try:
        return [l.split() for l in open(os.path.join(run, name)) if l.strip()]
    except FileNotFoundError:
        return []


relaunches = sorted(os.path.basename(p)[:-5] for p in glob.glob(os.path.join(run, "relaunch*.json")))
screens = sorted(os.path.basename(p)[:-5] for p in glob.glob(os.path.join(run, "screen-*.json")))
setups = sorted(os.path.basename(p)[:-5] for p in glob.glob(os.path.join(run, "setup-*.json")))
R = {n: load(n + ".json") for n in relaunches + screens + setups}
results = []  # (check, budget, measured, ok, detail)


def check(name, budget, measured, ok, detail=""):
    results.append((name, budget, measured, ok, detail))


broken_runs = [n for n in relaunches + screens if "error" in R[n] or "screenError" in R[n]]
if not relaunches or broken_runs:
    check("every run reported", "all", f"missing: {broken_runs or 'no relaunches'}", False,
          "; ".join(f"{n}: {R[n].get('error') or R[n].get('screenError')}" for n in broken_runs))

# Launch: the fastest relaunch (five by default), against the same budget. Anything else running on the Mac only
# ever adds time to a launch, never takes it away, so the fastest launch is the one nearest the build's own cost:
# a busy Mac no longer fails a build that is fine, and a build that is slow is slow on every launch. Each launch's
# time and the Mac's load when it started are printed beside the verdict, so a failure on a loaded Mac reads as one.
def load_of(n):
    try:
        return float(open(os.path.join(run, n + ".load")).read().split()[0])
    except (OSError, ValueError, IndexError):
        return None


def cores():
    try:
        return int(open(os.path.join(run, "cores.txt")).read().strip())
    except (OSError, ValueError):
        return None


LOADS = {n: load_of(n) for n in relaunches}
CORES = cores()


def launch_detail(values):
    each = ", ".join(f"{v:.0f}" + (f" (load {LOADS[n]:.1f})" if LOADS.get(n) is not None else "") for n, v in values)
    detail = f"each: {each}; median {statistics.median([v for _, v in values]):.0f}"
    loads = [l for l in LOADS.values() if l is not None]
    if loads and CORES and max(loads) > CORES:
        detail += (f". The Mac was loaded (load {max(loads):.1f} on {CORES} cores): run it again when the Mac is quiet "
                   "before reading this as a slower build")
    return detail


ff = [(n, R[n]["firstFrameMs"]) for n in relaunches if "firstFrameMs" in R[n]]
if ff:
    m = min(v for _, v in ff)
    check("first frame (process start to first frame, fastest launch)", f"<= {B['firstFrameMs']} ms", f"{m:.0f} ms",
          m <= B["firstFrameMs"], launch_detail(ff))
blk = [(n, R[n]["launchMainBlockedMs"]) for n in relaunches if "launchMainBlockedMs" in R[n]]
if blk:
    m = min(v for _, v in blk)
    check("main thread busy before the first frame (fastest launch)", f"<= {B['launchMainBlockedMs']} ms", f"{m:.0f} ms",
          m <= B["launchMainBlockedMs"], launch_detail(blk))

# Home: no picture changes after it is on screen (board #1496).
late = {n: R[n].get("homeLatePictures", 0) for n in relaunches}
worst = max(late.values()) if late else 0
detail = sorted({d for n in relaunches for d in R[n].get("homeLatePictureDetail", [])})
check("Home pictures that pop in after a relaunch (worst)", f"<= {B['homeLatePictures']}", worst,
      worst <= B["homeLatePictures"], "; ".join(detail[:6]))

# Covers already on the phone are never asked again on a relaunch (board #1378, BUG-1278).
covers = [(n, l) for n in relaunches for l in lines(n + ".hub.log") if len(l) > 2 and l[2].split(".")[0] == "getCoverArt"]
check("covers asked of the music server on a relaunch", f"<= {B['relaunchCoverRequests']}", len(covers),
      len(covers) <= B["relaunchCoverRequests"],
      "; ".join(f"{n} {' '.join(l[3:5])}" for n, l in covers[:6]))

# Every cloud call goes straight to www (board #1493): counted by the stand-in and by the probe.
bare = [(n, l[3]) for n in relaunches + screens + setups for l in lines(n + ".cloud.log") if len(l) > 3 and l[1] == "cassette.digital"]
probe_bare = sum(len(R[n].get("bareHostCalls", [])) for n in relaunches + screens + setups)
count = max(len(bare), probe_bare)
check("cloud calls to the bare cassette.digital", f"<= {B['bareHostCalls']}", count, count <= B["bareHostCalls"],
      "; ".join(sorted({p for _, p in bare})[:8]))

# No picture is decoded on the main thread (board #1499), checked inside the decoders.
mtd = [(n, s) for n in relaunches + screens + setups for s in R[n].get("mainThreadDecodes", [])]
check("pictures decoded on the main thread", f"<= {B['mainThreadDecodes']}", len(mtd),
      len(mtd) <= B["mainThreadDecodes"], "; ".join(sorted({s for _, s in mtd})[:6]))

# Scrolling (Apple counts 5 ms of hitch per second as noticeable, 10 as bad).
for n in screens:
    r = R[n]
    if "scrollHitchMsPerS" in r:
        v = r["scrollHitchMsPerS"]
        check(f"scroll stutter, {n[7:]}", f"<= {B['scrollHitchMsPerS']} ms/s", f"{v:.1f} ms/s",
              v <= B["scrollHitchMsPerS"], f"{r.get('scrollHitches')} hitches, worst frame {r.get('scrollWorstMs')} ms")
    if "screenLatePicturesOnOpen" in r:
        v = r["screenLatePicturesOnOpen"]
        check(f"pictures that pop in on opening {n[7:]}", f"<= {B['screenLatePicturesOnOpen']}", v,
              v <= B["screenLatePicturesOnOpen"])

# Memory, the highest of any measured run.
peaks = {n: R[n].get("memPeakMB", 0) for n in relaunches + screens}
if peaks:
    n, v = max(peaks.items(), key=lambda kv: kv[1])
    check("memory peak (any run)", f"<= {B['memPeakMB']} MB", f"{v} MB ({n})", v <= B["memPeakMB"])

# Pictures decoded far from their frame's size (board #1498): sharp at the true drawn size, no larger than needed.
off = sorted({k for n in relaunches + screens for k in R[n].get("picturesOffSize", [])})
check("pictures decoded off their frame's size", f"<= {B['picturesOffSize']}", len(off),
      len(off) <= B["picturesOffSize"], "; ".join(off[:6]))

def number(measured):
    try:
        return float(str(measured).split()[0])
    except ValueError:
        return None


# Each check's verdict: PASS, FAIL, or HELD (a known failure no worse than its held line).
verdicts = []
for name, budget, measured, ok, det in results:
    h = HELD.get(name)
    if not h:
        verdicts.append((name, budget, measured, "PASS" if ok else "FAIL", det))
    elif ok:
        verdicts.append((name, budget, measured, "FAIL", f"passes again: take its held line ({h['card']}) out of budgets.json"))
    elif number(measured) is not None and number(measured) <= h["at"]:
        verdicts.append((name, budget, measured, "HELD", f"{h['card']}, held at {h['at']} since {h['since']}: {h['why']}"))
    else:
        verdicts.append((name, budget, measured, "FAIL", f"worse than its held line ({h['card']}, {h['at']}). {det}".strip()))
unused = sorted(set(HELD) - {r[0] for r in results})
for name in unused:
    verdicts.append((name, "held", "not measured", "FAIL", "a held line names a check this run has none of: take it out"))

failed = [v for v in verdicts if v[3] == "FAIL"]
w = max(len(v[0]) for v in verdicts)
print()
print(f"ios-speed  {open(os.path.join(run, 'commit.txt')).read().strip() if os.path.exists(os.path.join(run, 'commit.txt')) else ''}")
for name, budget, measured, verdict, det in verdicts:
    print(f"  {verdict}  {name.ljust(w)}  {str(measured):>14}  (budget {budget})")
    if det and (verdict != "PASS" or "fastest launch" in name):
        print(f"          {det}")
summary = {"run": run, "passed": not failed, "checks": [
    {"check": v[0], "budget": v[1], "measured": v[2], "verdict": v[3], "detail": v[4]} for v in verdicts]}
json.dump(summary, open(os.path.join(run, "judge.json"), "w"), indent=2, default=str)
print()
held = [v for v in verdicts if v[3] == "HELD"]
tail = f", {len(held)} held" if held else ""
print(f"ios-speed: PASS{tail}" if not failed else f"ios-speed: FAIL ({len(failed)} of {len(verdicts)} checks{tail})")
sys.exit(1 if failed else 0)
