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

   The stand-in serves the radio catalog with each station's ladder reference and the stations' plain logo
   addresses fresh for no time (max-age=0), as the cloud and www.cassette.digital do.

   **Nothing reaches the real cloud or the real database.** The probe sends every cassette.digital,
   www and media call to the stand-in.
4. **Setup launches:**
   - The first launch signs in to the test server and reads the whole library.
   - The second keeps every album on the phone, the way a person's carried albums are.
   - The third opens Albums straight away, while its covers are still on their way from the computer
     (`screen-albums-new`, judged like the other screens): what a person sees the first time they open
     Albums after a first sync, or after albums arrived while the app was closed.
   - Two more let the covers land.
5. **Measured launches:**
   - five relaunches, each judged on what happens to Home after it, and the median one judged on its first frame
     and its main thread;
   - one launch each that opens Albums, Songs, Artists and Radio and scrolls them;
   - one that opens a mood mix's page with its cover on the phone but not in memory, as after a relaunch
     with Home's tile off screen. The test library has no moods, so the probe makes the mix, and a launch
     before it (setup-mix) puts the cover on the phone;
   - one that opens Search, whose start page draws a cover for each genre on the phone;
   - one that opens the mix page with its cover's decode ahead 400 ms slower, as on a busy phone
     (`screen-mix-slow`);
   - one that opens Radio twenty seconds after Home has read what's on, with every later read failing
     (`screen-radios-failread`): the cards open on the songs Home heard and keep them;
   - three that open Radio with what the phone heard out of date in one way each (`screen-radios-songended`,
     `-namesnewer`, `-namesonly`), judged by the On now cards' own check;
   - one on a phone that has never had the cloud's radio catalog, whose first read of it fails
     (`setup-radiocatalog`): Radio, opened after, must read it again;
   - one that leaves Home and comes back five times in a quarter of a minute, with the stand-in answering
     what's on four seconds late (`setup-homevisits`), and, last, the same in Offline Mode (`setup-offline`).
6. **judge.py compares each run with `budgets.json`.** Everything from the run is kept in
   `~/Library/Caches/cassette-ios-speed/runs/<time>/`:
   - the probe's log;
   - each run's numbers;
   - a screenshot;
   - the server and cloud calls.

## The checks

| Check | Fails on | Board |
|---|---|---|
| First frame | the median relaunch's first frame over the budget (the middle one of five by first frame) | #1494 |
| Main thread busy before the first frame | that same relaunch's over the budget | #1494, #1495 |
| Home pictures that pop in after a relaunch | any Home picture changing once Home is on screen | #1496 |
| Covers asked of the music server on a relaunch | any cover already on the phone asked again | #1378 |
| Calls to the bare cassette.digital | any (each one waits on a redirect to www first) | #1493 |
| Pictures decoded on the main thread | any: the probe counts them inside the decoders (PictureDecodeGuard), on every screen, the mix page's included | #1499, #1574 |
| Scroll stutter, per list | frames held past their time, in ms per second of scrolling | |
| Pictures that pop in on opening a list | more than the budget landing after the list is pushed | #1496 |
| What's-on reads over Home visits | more than one read per On now station (6 in the test catalog) over five visits on a slow network, or any in Offline Mode | #1573 |
| Pictures empty as a list slides in | any picture an empty square as the screen slides in that fills a moment later | #1574 |
| Main-thread decodes on the slowed mix page | more than the one cover build 16 decoded there (`screen-mix-slow`) | #1574 |
| Cloud pictures asked again on a relaunch | any picture from the cloud (a station logo, a ladder picture, a mix cover) asked again on a relaunch | #1573 |
| Picture references kept | the loader keeping more than 2,000 ladder references after 5,000 more arrive | #1573 |
| On now cards on their description once Radio settles | any On now card still showing its station's description when every station in the test says what's on | #1573 |
| On now lines taken back or changed without motion | any On now card line that changes without its rise, or trades what the card said for another answer or back for the station's description, on any Radio launch | #1573 |
| Words that change on opening a list | any line on screen that says one thing as the list slides in and another before it settles (four seconds) | #1573 |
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
- When it passes its budget, it reads PASS and says its line can come out. Take the line out once it has
  passed on three runs, in the change that fixed it. It never fails the run: it used to, and one lucky run
  on a busy Mac failed a release check on that alone (board #1589). `test_judge.py` holds these rules, and
  the check runs it before anything else.

Nothing is held now. Albums and Radio were held from 2026-12-14 to 2026-12-15 for card #1573; see the
budget history.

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
- **A new screen:** add its name to `IOS_SPEED_SCREENS` and teach `PerfProbe.push` to open it. `PerfProbe.push`
  also opens `album` (the biggest record), `artist` (the artist with the most records) and `playlists`, which
  are not in the default list; name them in `IOS_SPEED_SCREENS` to measure them. `carplay` builds CarPlay's
  first page of Albums on the phone, as a car would ask for it, and times it.
- **The probe:** it is in the app, under `PERF_PROBE` only. Anything it needs from the app goes behind
  `#if DEBUG || PERF_PROBE`.
- **Settings:**
  - `IOS_SPEED_HOME` is where the library, builds and runs go. It must stay outside iCloud.
  - `IOS_SPEED_ND_PORT` is the first of the three ports (default 4751).
  - `IOS_SPEED_SIM` is the simulator's name.
  - `IOS_SPEED_RELAUNCHES` is how many relaunches are measured.
  - `IOS_SPEED_RECORD=1` keeps a screen recording of each list's launch beside its numbers (`screen-<name>.mov`),
    for the before and after pictures a visible change goes to the founder with.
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
- 2026-12-14, the launch checks judge the median of five relaunches, not of three, against the same
  budgets, both numbers from the one median launch (the hostile reads):
  - Why five: the median of three failed fine builds whenever the Mac was busy (647 and 370 ms at load
    36-52). Five launches make the middle one steadier than three do; a Mac busy through every launch
    still fails the build, and the verdict then says so.
  - Why not the fastest: it was tried first and hid a slowdown. A run of 739c586f (597, 570, 569, 560,
    563 ms) passed at exactly 560 with four launches of five over the budget, and its first frame and
    main thread numbers came from different launches. The median launch fails it, at 569 and 334.
  - Two runs before the 12-14 fixes failed on every launch (619-655 and 390-416 ms). The one run of build 15
    kept (e17eb838) measured 480 and 245 ms, but its Home had 3 cells on screen at the first frame where
    later builds have 9, so it is not like-for-like and sets no bar.
  - Each launch's time and the Mac's load when it started are printed beside the verdict. When the
    median launch fails and its load was over the Mac's core count, the verdict says the Mac was busy:
    rerun on a quiet Mac. It still fails.
- 2026-12-15, card #1573, the held lines for Albums and Radio come out:
  - Albums was the rig, not the app. The stand-in cloud answered the artwork manifest with nothing, so the
    phone never ran its owned-album cover backfill, and opening Albums fetched its covers from the computer
    for the first time (11 pop-ins). A person's phone has them already. The stand-in now answers the manifest,
    the backfill fetches every owned cover during setup, and Albums reads 0 on today's code.
  - Radio was the app. The six On now logos were fetched as the screen slid in (6 pop-ins on 16's code with
    the rig fixed). Home now puts them on the phone a moment after it settles, and Radio decodes them while it
    is pushed and takes them before its first layout, waiting two frames at most. Radio reads 0.
- 2026-12-15, the check runs `test_judge.py` before anything else, so a judging rule that fails a good run
  or passes a bad one is caught in a second (card #1589).
- 2026-12-15, the mix page joins the default screens (card #1574). It decoded its cover on the main thread when
  the cover was on the phone but not in memory; it now decodes it off the main thread while the page is built and
  puts it in before the page slides in. Without the fix the check fails on it (a main-thread decode).
- 2026-12-15, Search joins the default screens. Its start page decoded each genre's cover on the main thread
  as it slid in (5 in the test library); it now decodes them off the main thread before drawing the genres.
- 2026-12-15, card #1573 again, after the navigator's read of the before and after strips:
  - The Albums line above was half right. The stand-in did starve the backfill, but a person's phone does not
    have every cover already either: album covers come to the phone in that backfill, which runs when the app
    is open (it polls while active, never in the background), two at a time. Albums opened on the first launch
    after the music landed had 9 covers pop in (run 20261215-091129). The check now opens Albums on that
    launch (`screen-albums-new`), and the backfill fetches in the Albums list's order, so the top of the
    list comes first. Fetching the covers along with the music itself is on the board as its own card.
  - Radio's On now cards opened on each station's description and traded it for the song a moment later,
    as the page slid in. The probe now counts words that change in place while a screen opens, with a
    budget of 0. A card whose song the phone heard in the last minutes (Home reads them, a couple of seconds
    after it settles) opens saying it.
- 2026-12-15, card #1573, after the navigator's hostile read of the branch: Home's read-ahead of what's on (the
  On now cards' songs) went out two seconds after every appearance of Home, even once Home had gone, with nothing
  to stop a second read while one was out, and in Offline Mode. On a slow network five Home visits made 12 reads.
  Every read of what's on now goes through one reader that joins a read already out; Home's read-ahead asks each
  station at most once a minute whatever came of it, never offline or in Offline Mode, and is cancelled when Home
  goes. The check counts the reads over five visits (at most 6) and in Offline Mode (none). Cassette clears Offline
  Mode at launch and offers no way to turn it on, so the probe turns it on once Home is up, as the app icon's old
  quick action did. Having no network is guarded the same way but not checked: the simulator shares the Mac's.
- 2026-12-15, card #1573, the same read: an On now card could go from a song back to its description. A failed read
  counted as "the station says nothing", so the card traded the song it opened on for the description; it now keeps
  what it shows (a station that really says nothing still goes back to its description). A card opens on what the
  phone already heard only while it is still on: a song heard in the last 45 seconds, or a show that has not said
  it ended, heard in the last 150. The on-now names Home reads every 30 seconds, when newer, confirm it or rule it
  out, and never open a card on their own: they carry no end time, so "until 3:00 PM" would arrive after the card
  had settled. A line that changes on a settled card rises in as the song line does. Radio opened when every read
  after Home's fails (`screen-radios-failread`) must change no words as it opens. Three more launches each break one
  of the other rules on build 16's code, and are judged by a check on the On now cards alone (a line that changes
  without motion, or trades what a card said for another answer or its description), since their cards reveal
  what's on as today: a song heard 53 seconds before Radio opens (`screen-radios-songended`), a show heard before
  newer names say a song (`-namesnewer`), and names alone with the end time in the next read (`-namesonly`). In
  these launches and the failed-read one the stand-in answers Radio's own reads half a second late, as a phone's
  network does: answered at once, a card's change landed before Radio's first frame, and with the cards fix taken
  out the failed-read launch passed. A last check needs no timing at all: once Radio settles, no On now card may
  still show its description.
- 2026-12-15, card #1574, the same read: the mix page waited two frames for its cover's decode ahead, and when that
  ran late it slid in with an empty square, lit neutral, then took the cover without a fade and lit again. Build
  16 decoded the cover on the main thread and was never empty. A decode not done after the two frames is now done
  there, as build 16 did. The probe counts pictures that are an empty square as a screen slides in, with a budget of
  0, and opens the mix page with its decode 400 ms slower (`screen-mix-slow`), where the one main-thread decode is
  allowed. At 100 ms slower the page's own setup outlasts the decode on the simulator, and build 16's ahead code
  slides in with the cover too.
- 2026-12-15, card #1573, the same read: Home's fetch of the On now logos ahead paid off only on the rig. A phone that
  has never opened Radio has only the bundled catalog, with no ladder references, so it fetched the plain addresses
  on www.cassette.digital, which the site serves fresh for no time (max-age=0): the copy could never be read ahead,
  and every launch fetched it again. The rig served those addresses for 30 days and its catalog had no references,
  so it saw neither. The stand-in now serves both as the cloud does. Home fetches the cloud's catalog first (once,
  only while the phone has never had it) and fetches only ladder copies (30 days, 6 KB at the card's size). The
  check counts cloud pictures asked again on a relaunch, and Radio's pop-ins on opening catch a logo not read
  ahead. The loader's ladder references are capped at 2,000, the oldest quarter forgotten at once. Since Home now
  asks for the catalog too, a call while one is out waits for it, and only an answer counts as this launch's read:
  Radio opened while Home's read was out drew the bundled copy, and one opened after Home's read failed never asked
  again. `setup-radiocatalog` fails Home's read and needs Radio to end on the cloud's catalog.
