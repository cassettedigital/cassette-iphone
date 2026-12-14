# ios-speed: the iPhone's speed check

Run it on the Mac before every TestFlight upload. It is the iPhone's `pnpm speed`. The founder asked on
2026-12-11 for phone checks to run "locally before release", and on 2026-12-09 that a fix counts as done only
when a check fails if the problem comes back.

```sh
BuildTools/ios-speed/ios-speed.sh
```

It takes about 15 minutes. It ends with one line per check and `ios-speed: PASS`, or `FAIL (n of 16 checks)`
with what broke each budget. Exit 0 means pass, 1 means a budget was broken, and 2 means the check itself
could not run (a build error, or no music server). A launch number can drift on a busy Mac: if only the
first frame or the main-thread time fails by a few milliseconds, close what else is running and run it again
before looking for a cause.

**Don't upload a build that fails.** Fix it, or ask the founder to raise the budget and write the reason
below.

## What it does

1. **It builds a Release app with the `PERF_PROBE` condition.** `Amperfy/PerfProbe.swift` compiles only
   under it, and so do the sign-in hooks the check uses. No shipped build sets it.
2. **It installs the app fresh on its own simulator,** "ios-speed iPhone 17". It resets that simulator's
   keychain first, because a sign-in kept there outlives an uninstall.
3. **It starts three servers on this Mac:**
   - the Navidrome inside Cassette for Mac, serving a generated library of 48 artists, 160 albums and 960 songs
     (silent tracks and drawn covers, never anyone's music);
   - a small front for that server that logs every call;
   - a stand-in cloud that answers the cloud calls the app makes and logs them.

   **Nothing reaches the real cloud or the real database.** The probe sends every cassette.digital,
   www and media call to the stand-in.
4. **Setup launches:**
   - The first launch signs in to the test server and reads the whole library.
   - The second keeps every album on the phone, the way a person's carried albums are.
   - Two more let the covers land.
5. **Measured launches:**
   - five relaunches, each judged on what happens to Home after it, and the fastest judged on its first frame;
   - one launch each that opens Albums, Songs, Artists and Radio and scrolls them.
6. **judge.py compares each run with `budgets.json`.** Everything from the run is kept in
   `~/Library/Caches/cassette-ios-speed/runs/<time>/`:
   - the probe's log;
   - each run's numbers;
   - a screenshot;
   - the server and cloud calls.

## The checks

| Check | Fails on | Board |
|---|---|---|
| First frame | the fastest relaunch's first frame over the budget | #1494 |
| Main thread busy before the first frame | the fastest relaunch's over the budget | #1494, #1495 |
| Home pictures that pop in after a relaunch | any Home picture changing once Home is on screen | #1496 |
| Covers asked of the music server on a relaunch | any cover already on the phone asked again | #1378 |
| Calls to the bare cassette.digital | any (each one waits on a redirect to www first) | #1493 |
| Pictures decoded on the main thread | any: the probe counts them inside the decoders (PictureDecodeGuard) | #1499 |
| Scroll stutter, per list | frames held past their time, in ms per second of scrolling | |
| Pictures that pop in on opening a list | more than the budget landing after the list is pushed | #1496 |
| Memory peak | any run over the budget | #1499 |
| Pictures decoded off their frame's size | a picture smaller than its frame, or more than one ladder step bigger | #1498 |

The numbers are simulator numbers on this Mac. They are a best case and they rank builds; they are not the
times a phone shows. A real-device check is the founder's, on their own phone.

## Held checks

A check that fails for a known reason, with a board card that fixes it, is held in `budgets.json`
under `held`. This works the way the website's `scripts/ci/known-red.json` holds its tests:

- The line names the check, the number it is held at, the card, the date and why.
- The check reads HELD, not FAIL, while it is no worse than that number, and the run still passes.
- It fails if it gets worse.
- It also fails once it passes its budget again, until the change that fixed it takes the line out.

Held on 2026-12-14, card #1573: covers and logos landing as Albums and Radio slide in. Home no longer
does this (#1496); a newly opened list still starts each picture only when its cell is laid out.

## Proving a check works

Every check has failed on purpose at least once, and that is how you know it isn't just passing:

- Run `ios-speed.sh --repo <dir>` on a copy of the repository with the problem put back.
- On 2026-12-14 the build before the #1378 and #1493-#1499 fixes failed 7 of the 16 checks: first frame,
  main-thread time, Home pop-ins, covers asked again, bare-domain calls, and pop-ins opening Albums and Radio.
- The four that build already passed (scroll stutter, main-thread decodes, memory, picture sizes) were each
  broken on purpose in one copy: 30 ms of work and a main-thread decode in each Albums tile, 200 MB held by
  the Albums screen, and covers decoded at 1x on a 3x screen. Each of those checks failed.

## Changing it

- **A budget:** only with the founder's yes, and a line here saying why.
- **A new screen:** add its name to `IOS_SPEED_SCREENS` and teach `PerfProbe.push` to open it.
- **The probe:** it is in the app, under `PERF_PROBE` only. Anything it needs from the app goes behind
  `#if DEBUG || PERF_PROBE`.
- **Settings:**
  - `IOS_SPEED_HOME` is where the library, builds and runs go. It must stay outside iCloud.
  - `IOS_SPEED_ND_PORT` is the first of the three ports (default 4751).
  - `IOS_SPEED_SIM` is the simulator's name.
  - `IOS_SPEED_RELAUNCHES` is how many relaunches are measured.
  - `NAVIDROME` is the server binary.
  - `IOS_SPEED_SPM` is where Swift packages are fetched to (default inside `IOS_SPEED_HOME`).

## Budget history

- 2026-12-14, first budgets, from the runs before and after the #1378 and #1493-#1499 fixes on this Mac
  (Apple Silicon, iPhone 17 simulator):
  - First frame 560 ms and main-thread time 330 ms. Before: medians 639 and 403. After: every launch
    518-557 and 287-326. A regression the size of the 55-model load (about 40 ms) breaks them.
    On round-player-sheet (2b87ae4d), the line these fixes were rebased onto: 631 and 402 before,
    551 and 318 after.
  - Memory 120 MB, about one and a half times the 76 MB peak seen.
  - Scroll stutter 5 ms a second, Apple's line for a hitch a person notices.
  - Home pop-ins, covers asked again, bare-domain calls, main-thread decodes and pictures off size: 0,
    since each is a bug when it happens at all.
  - Pop-ins on opening a list: 1, with Albums and Radio held (card #1573).
- 2026-12-14, the launch checks judge the fastest of five relaunches, not the median of three, against
  the same budgets (the hostile read):
  - Why: other work on the Mac only ever adds time to a launch. The median of three failed a fine build
    whenever the Mac was busy (647 and 370 ms at load 36-52; 569 and 334 in another run of 739c586f,
    where the fastest of five was 560 and 323). A slow build is slow on every launch: the runs before
    the fixes had no launch under 619 and 390, so the fastest still fails them.
  - What it costs: on a quiet Mac the fastest launch sat 6-22 ms under the median, so a regression has
    to be that much bigger to fail. The budgets did not move.
  - Each launch's time and the Mac's load when it started are printed beside the verdict. A failure with
    the load over the Mac's core count says so: run it again on a quiet Mac before reading it as a slower
    build. It still fails.
