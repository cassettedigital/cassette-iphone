# test_judge.py : holds judge.py's verdicts on made-up runs, so a change to its rules can't quietly fail a good
# release check or pass a bad one. No simulator, no build: python3 -I BuildTools/ios-speed/test_judge.py
# Exit 0 when every case reads as it should.
#
# Board #1589 (2026-12-14): a held check that read under its budget once, a lucky run on a busy Mac, failed the
# whole release check. A held check that passes reads PASS now and never fails the run; one worse than its held
# line still fails.
import json, os, subprocess, sys, tempfile

HERE = os.path.dirname(os.path.abspath(__file__))
JUDGE = os.path.join(HERE, "judge.py")
BUDGETS = json.load(open(os.path.join(HERE, "budgets.json")))["budgets"]

HELD_LINE = {"check": "pictures that pop in on opening radios", "at": 6, "card": "#0000", "since": "2026-12-15",
             "why": "a held line for this test"}


def run(radios_late, held):
    """judge.py on a run that meets every budget, with Radio's pop-ins at `radios_late`. Returns (exit, verdicts)."""
    with tempfile.TemporaryDirectory() as d:
        launch = {"firstFrameMs": BUDGETS["firstFrameMs"] - 50, "launchMainBlockedMs": BUDGETS["launchMainBlockedMs"] - 50,
                  "homeLatePictures": 0, "memPeakMB": 50, "mainThreadDecodes": [], "picturesOffSize": [],
                  "bareHostCalls": []}
        for n in range(1, 4):
            json.dump(launch, open(os.path.join(d, f"relaunch{n}.json"), "w"))
        for screen, late in (("albums", 0), ("radios", radios_late)):
            json.dump({**launch, "scrollHitchMsPerS": 0.5, "scrollHitches": 1, "scrollWorstMs": 20,
                       "screenLatePicturesOnOpen": late}, open(os.path.join(d, f"screen-{screen}.json"), "w"))
        budgets = os.path.join(d, "budgets.json")
        json.dump({"budgets": BUDGETS, "held": held}, open(budgets, "w"))
        out = subprocess.run([sys.executable, "-I", JUDGE, d, budgets], capture_output=True, text=True)
        verdicts = {c["check"]: c["verdict"] for c in json.load(open(os.path.join(d, "judge.json")))["checks"]}
        return out.returncode, verdicts, out.stdout


CASES = [
    # (what, Radio's pop-ins, held lines, exit judge.py must give, Radio's verdict)
    ("a clean run passes", 0, [], 0, "PASS"),
    ("over the budget with no held line fails", 3, [], 1, "FAIL"),
    ("a held check no worse than its line is HELD, and the run passes", 5, [HELD_LINE], 0, "HELD"),
    ("a held check worse than its line fails", 7, [HELD_LINE], 1, "FAIL"),
    # board #1589: this one used to fail the whole run.
    ("a held check that passes in one run (a lucky run) passes, and never fails the run", 0, [HELD_LINE], 0, "PASS"),
]

failed = 0
for what, late, held, want_exit, want_verdict in CASES:
    code, verdicts, out = run(late, held)
    got = verdicts.get("pictures that pop in on opening radios")
    ok = code == want_exit and got == want_verdict
    print(f"{'ok  ' if ok else 'FAIL'} {what}: exit {code}, Radio {got}")
    if not ok:
        failed += 1
        print(f"     wanted exit {want_exit} and {want_verdict}\n" + "".join(f"     {l}\n" for l in out.splitlines()))
print("test_judge: PASS" if not failed else f"test_judge: FAIL ({failed} of {len(CASES)})")
sys.exit(1 if failed else 0)
