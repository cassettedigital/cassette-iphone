# judge.py <run-dir> <budgets.json> : reads one ios-speed run (the probe's results and the servers' call logs) and
# holds it to the budgets. Prints one line per check and exits 1 when any budget is broken.
import json, os, sys, glob

run, budgets_path = sys.argv[1], sys.argv[2]
CONF = json.load(open(budgets_path))
B = CONF["budgets"]
# Known failures, each held by its check's name with the board card that fixes it, the way the website's
# scripts/ci/known-red.json holds tests: a held check reads HELD while it is no worse than "at" and fails when
# it gets worse. One that passes its budget reads PASS and says its line can come out once it passes on three
# runs; it never fails the run. It used to, and a lucky run on a busy Mac failed a release check on that alone
# (board #1589): one run under the budget doesn't show the problem is gone. test_judge.py holds this.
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

# Launch: the median launch of the relaunches (five by default), against the budgets. Both numbers are that one
# launch's, the one in the middle by its first frame (of an even count, the slower of the two middle ones), so the
# first frame and the main thread are judged on the same launch. The fastest launch was tried first and passed a run
# with four launches of five over the budget (the second hostile read, 2026-12-14). Each launch's own load average
# when it started is kept beside it: a failure whose launch started on a Mac busier than its cores says so, and still
# fails.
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
timed = [n for n in relaunches if "firstFrameMs" in R[n] and "launchMainBlockedMs" in R[n]]
if timed:
    by_frame = sorted(timed, key=lambda n: (R[n]["firstFrameMs"], n))
    mid = by_frame[len(by_frame) // 2]
    each = ", ".join(
        f"{R[n]['firstFrameMs']:.0f}/{R[n]['launchMainBlockedMs']:.0f}"
        + (f" (load {LOADS[n]:.1f})" if LOADS.get(n) is not None else "") for n in timed)

    def launch_detail(ok):
        detail = f"the median launch is {mid}; each launch, first frame/main thread in ms: {each}"
        busy = LOADS.get(mid)
        if not ok and busy is not None and CORES and busy > CORES:
            detail += (f". The Mac was busy (load {busy:.1f} on {CORES} cores when {mid} started): "
                       "rerun on a quiet Mac")
        return detail

    ff, blk = R[mid]["firstFrameMs"], R[mid]["launchMainBlockedMs"]
    ok = ff <= B["firstFrameMs"]
    check(f"first frame (process start to first frame, median of {len(timed)} launches)",
          f"<= {B['firstFrameMs']} ms", f"{ff:.0f} ms", ok, launch_detail(ok))
    ok = blk <= B["launchMainBlockedMs"]
    check("main thread busy before the first frame (the same launch)",
          f"<= {B['launchMainBlockedMs']} ms", f"{blk:.0f} ms", ok, launch_detail(ok))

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

# What's on, read ahead by Home (board #1573): at most once per On now station however often Home appears, nothing
# once Home has gone, and nothing in Offline Mode. Counted at the stand-in, which answers slowly for the visits launch.
def now_playing_reads(n):
    return sum(1 for l in lines(n + ".cloud.log") if len(l) > 3 and l[3] == "/api/radio/now-playing")


for n, name, budget in (("setup-homevisits", "what's-on reads over five Home visits on a slow network", "homeVisitReads"),
                        ("setup-offline", "what's-on reads over Home visits in Offline Mode", "offlineReads")):
    if n in R:
        v = now_playing_reads(n)
        visited = "homeVisits" in R[n]
        check(name, f"<= {B[budget]}", v, visited and v <= B[budget],
              "one read per On now station at most" if visited else f"{n}: the visits did not run ({R[n].get('error')})")

# Pictures from the cloud already on the phone are never asked again on a relaunch (board #1573: the On now logos,
# fetched ahead by Home, which the website serves fresh for no time unless they come from the image ladder).
PICTURE_PATHS = ("/i/", "/radio-art/", "/playlist-covers/", "/api/covers/")
asked = [(n, l[3]) for n in relaunches for l in lines(n + ".cloud.log") if len(l) > 3 and l[3].startswith(PICTURE_PATHS)]
check("cloud pictures asked again on a relaunch", f"<= {B['relaunchCloudPictureRequests']}", len(asked),
      len(asked) <= B["relaunchCloudPictureRequests"], "; ".join(sorted({p.split('/x/')[0] for _, p in asked})[:6]))

# The mix page whose cover's decode ahead is late decodes the cover on the main thread before it slides in, as
# build 16 did every time (board #1574): one decode, never an empty square (judged with every screen above).
if "screen-mix-slow" in R:
    v = len(R["screen-mix-slow"].get("mainThreadDecodes", []))
    check("pictures decoded on the main thread when the mix cover's decode ahead is late", "<= 1", v, v <= 1,
          "build 16 decoded it there every time")

# A phone that has never had the cloud's radio catalog, whose first read of it fails, still gets it when Radio opens.
if "setup-radiocatalog" in R:
    r = R["setup-radiocatalog"]
    fresh, cloud = r.get("radioCatalogFreshAtStart") is True, r.get("radioCatalogFromCloud") is True
    check("Radio's catalog after Home's read of it failed", "the cloud's", "the cloud's" if cloud else "the bundled copy",
          fresh and cloud, "" if fresh else f"the launch did not start without the catalog ({r.get('error')})")

# The ladder references the picture loader remembers stay capped however many answers arrive.
flood = [R[n]["cloudRefsAfterFlood"] for n in setups if "cloudRefsAfterFlood" in R[n]]
if flood:
    check("picture references kept after 5,000 more", f"<= {B['cloudPictureRefs']}", flood[0],
          0 <= flood[0] <= B["cloudPictureRefs"])
    # The radio catalog's station marks keep their ladder copies through it (board #1573): the catalog is read once a
    # launch, so a mark forgotten loads from its plain address, fresh for no time, until the next.
    lost = [R[n].get("catalogMarksLostAfterFlood") for n in setups if "cloudRefsAfterFlood" in R[n]][0]
    check("station logos' ladder copies forgotten after 5,000 more", f"<= {B['catalogMarksLost']}",
          "not measured" if lost is None else lost, lost is not None and lost <= B["catalogMarksLost"])

# No picture is decoded on the main thread (board #1499), checked inside the decoders.
# The slowed mix page (screen-mix-slow) is judged on its own below: it decodes its cover there on purpose.
mtd = [(n, s) for n in relaunches + screens + setups if n != "screen-mix-slow" for s in R[n].get("mainThreadDecodes", [])]
check("pictures decoded on the main thread", f"<= {B['mainThreadDecodes']}", len(mtd),
      len(mtd) <= B["mainThreadDecodes"], "; ".join(sorted({s for _, s in mtd})[:6]))

# Scrolling (Apple counts 5 ms of hitch per second as noticeable, 10 as bad).
RADIO_REVEALS = {"screen-radios-songended", "screen-radios-namesnewer", "screen-radios-namesonly"}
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
    # Pictures that are an empty square as a screen slides in and fill a moment later (board #1574: the mix page's
    # cover, when its decode ahead ran late, slid in empty and the page lit neutral, then re-lit).
    if "screenBlankPicturesOnOpen" in r:
        v = r["screenBlankPicturesOnOpen"]
        check(f"pictures empty as {n[7:]} slides in", f"<= {B['screenBlankPicturesOnOpen']}", v,
              v <= B["screenBlankPicturesOnOpen"])
    # Words that change in place as a screen opens (board #1573): a line saying one thing as the screen slides in
    # and another a moment later, the way On now traded each station's description for its song.
    # The On now card launches open with stations the phone knows nothing current about, so their cards reveal what's
    # on (today's look); they are judged by the next check alone.
    if "screenLateWordsOnOpen" in r and n not in RADIO_REVEALS:
        v = r["screenLateWordsOnOpen"]
        check(f"words that change on opening {n[7:]}", f"<= {B['screenLateWordsOnOpen']}", v,
              v <= B["screenLateWordsOnOpen"], "; ".join(r.get("screenLateWordsDetail", [])[:4]))
    # On now's cards (board #1573): no line changes without motion, and no card trades what it said for another answer
    # or back for its description, on any Radio launch.
    # Every station in the speed check says what's on, so once Radio settles no On now card shows its description: a
    # card that opened on what the phone heard and lost it to a failed read would (board #1573).
    if "screenRadioCardsOnDescription" in r and n.startswith("screen-radios"):
        v = r["screenRadioCardsOnDescription"]
        check(f"On now cards on their description once {n[7:]} settles", f"<= {B['radioCardsOnDescription']}", v,
              v <= B["radioCardsOnDescription"])
    # A card with no network line (a station whose network is its own name, KEXP) has no empty line left in its stack
    # lifting its words (board #1573); the samename launch must have had such cards to say so.
    if "screenRadioEmptyMetaShown" in r and n.startswith("screen-radios"):
        v = r["screenRadioEmptyMetaShown"]
        tested = n != "screen-radios-samename" or r.get("screenRadioCardsNoMeta", 0) > 0
        check(f"On now cards with an empty line lifting their words on {n[7:]}", f"<= {B['radioEmptyMetaShown']}", v,
              tested and v <= B["radioEmptyMetaShown"], "" if tested else "no card without a network line came up")
    # Back on Radio after a minute away with every read failing (board #1573): no card still says a song past its
    # window or a show past its end, and none changes a line without motion.
    if n == "screen-radios-stale":
        stale, unanimated = r.get("screenRadioStaleAfterBack"), r.get("screenRadioBackUnanimated")
        check("On now cards still on an old song or an ended show, back on Radio", f"<= {B['radioStaleAfterBack']}",
              "not measured" if stale is None else stale, stale is not None and stale <= B["radioStaleAfterBack"],
              "" if stale is not None else f"the launch never came back to Radio ({r.get('error')})")
        check("On now lines changed without motion, back on Radio", f"<= {B['radioLinesTakenBack']}",
              "not measured" if unanimated is None else unanimated,
              unanimated is not None and unanimated <= B["radioLinesTakenBack"],
              "; ".join(r.get("screenRadioBackDetail", [])[:3]))
    if "screenRadioLinesTakenBack" in r and n.startswith("screen-radios"):
        v = r["screenRadioLinesTakenBack"]
        check(f"On now lines taken back or changed without motion on {n[7:]}", f"<= {B['radioLinesTakenBack']}", v,
              v <= B["radioLinesTakenBack"], "; ".join(r.get("screenRadioLinesDetail", [])[:3]))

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
        verdicts.append((name, budget, measured, "PASS",
                         f"held for {h['card']} and passes in this run: take its held line out of budgets.json "
                         "once it passes on three runs"))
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
    if det and (verdict != "PASS" or name.startswith("first frame (") or name in HELD):
        print(f"          {det}")
summary = {"run": run, "passed": not failed, "checks": [
    {"check": v[0], "budget": v[1], "measured": v[2], "verdict": v[3], "detail": v[4]} for v in verdicts]}
json.dump(summary, open(os.path.join(run, "judge.json"), "w"), indent=2, default=str)
print()
held = [v for v in verdicts if v[3] == "HELD"]
tail = f", {len(held)} held" if held else ""
print(f"ios-speed: PASS{tail}" if not failed else f"ios-speed: FAIL ({len(failed)} of {len(verdicts)} checks{tail})")
sys.exit(1 if failed else 0)
