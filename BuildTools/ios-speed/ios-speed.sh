#!/bin/bash
# ios-speed: the iPhone's speed check, run on this Mac before every TestFlight upload (founder, 2026-12-11:
# "Locally before release"). The iPhone's `pnpm speed`. How to read and change it: BuildTools/ios-speed/README.md.
#
#   BuildTools/ios-speed/ios-speed.sh               build, set up, measure, judge (about 15 minutes)
#   BuildTools/ios-speed/ios-speed.sh --no-build    measure the app built last time
#   BuildTools/ios-speed/ios-speed.sh --repo <dir>  build and measure another checkout (a deliberate regression)
#
# It builds a Release app with the PERF_PROBE condition (Amperfy/PerfProbe.swift), installs it fresh on its own
# simulator, signs it in to its own test music server (a generated library, never anyone's music) and a stand-in
# cloud on this Mac (nothing reaches the real cloud), then relaunches it and opens lists the way a person does.
# It fails when a budget in budgets.json is broken: the first frame, a cover asked again on a relaunch, a Home
# picture popping in, a call to the bare cassette.digital, a picture decoded on the main thread, scroll stutter,
# memory. Exit 0 = pass, 1 = a budget broken, 2 = the check itself could not run.
set -u
HERE=$(cd "$(dirname "$0")" && pwd)
REPO=$(cd "$HERE/../.." && pwd)
BUILD=1
while [ $# -gt 0 ]; do
  case "$1" in
    --no-build) BUILD=0 ;;
    --repo) REPO=$(cd "$2" && pwd); shift ;;
    *) echo "unknown option $1" >&2; exit 2 ;;
  esac
  shift
done

export DEVELOPER_DIR=${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}
H=${IOS_SPEED_HOME:-$HOME/Library/Caches/cassette-ios-speed}  # outside iCloud: library, servers, builds, runs
ND_PORT=${IOS_SPEED_ND_PORT:-4751}; FRONT_PORT=$((ND_PORT + 1)); CLOUD_PORT=$((ND_PORT + 2))
SIM_NAME=${IOS_SPEED_SIM:-ios-speed iPhone 17}
RUNTIME=${IOS_SPEED_RUNTIME:-com.apple.CoreSimulator.SimRuntime.iOS-26-5}
NAVIDROME=${NAVIDROME:-/Applications/Cassette.app/Contents/Resources/navidrome}
SCREENS=${IOS_SPEED_SCREENS:-albums songs artists radios mix search}
RELAUNCHES=${IOS_SPEED_RELAUNCHES:-5}
APP_ID=digital.cassette.player
USER_PW=speed
STAMP=$(date +%Y%m%d-%H%M%S)
RUN=$H/runs/$STAMP
mkdir -p "$H/work" "$RUN"
say() { echo "ios-speed: $*"; }
die() { echo "ios-speed: $*" >&2; stop_servers; exit 2; }

for tool in xcodebuild python3 ffmpeg curl; do command -v $tool >/dev/null || die "needs $tool"; done
[ -x "$NAVIDROME" ] || die "needs a Navidrome binary (set NAVIDROME=…; the Cassette Mac app carries one)"

# --- servers: our own Navidrome, its logging front, the stand-in cloud. Stopped by their own PIDs only. -----------
stop_servers() {
  for f in nd front cloud; do
    p=$(cat "$H/work/$f.pid" 2>/dev/null) && [ -n "$p" ] && kill "$p" 2>/dev/null
    rm -f "$H/work/$f.pid"
  done
}
trap stop_servers EXIT
# The judge's own rules first (a second, no simulator): a rule that fails a good run or passes a bad one is caught
# before fifteen minutes are spent on it (board #1589).
python3 -I "$HERE/test_judge.py" > "$RUN/test-judge.log" 2>&1 || { cat "$RUN/test-judge.log" >&2; die "judge.py's own test failed"; }

port_free() { ! lsof -nP -iTCP:"$1" -sTCP:LISTEN >/dev/null 2>&1; }
for p in $ND_PORT $FRONT_PORT $CLOUD_PORT; do
  port_free $p || die "port $p is taken (set IOS_SPEED_ND_PORT to move all three)"
done

if [ ! -f "$H/library/.done" ]; then
  say "making the test library (once, a few minutes)"
  rm -rf "$H/library"; mkdir -p "$H/library"
  python3 -I "$HERE/gen-library.py" "$H/library" || die "library generation failed"
  touch "$H/library/.done"
fi

mkdir -p "$H/nd/data" "$H/nd/cache"
ND_ADDRESS=127.0.0.1 ND_PORT=$ND_PORT ND_DATAFOLDER=$H/nd/data ND_MUSICFOLDER=$H/library ND_CACHEFOLDER=$H/nd/cache \
  ND_LOGLEVEL=error ND_SCANNER_SCHEDULE=0 ND_ENABLEEXTERNALSERVICES=false ND_LASTFM_ENABLED=false ND_SPOTIFY_ID= \
  ND_ENABLEINSIGHTSCOLLECTOR=false ND_COVERARTQUALITY=85 \
  "$NAVIDROME" > "$H/work/nd.log" 2>&1 &
echo $! > "$H/work/nd.pid"
python3 -I "$HERE/hub-front.py" $FRONT_PORT $ND_PORT "$RUN/hub-calls.log" > "$H/work/front.log" 2>&1 &
echo $! > "$H/work/front.pid"
rm -f "$H/work/radio-mode"
python3 -I "$HERE/standin-cloud.py" $CLOUD_PORT "$RUN/cloud-calls.log" "$HERE/fixtures/radio-catalog.json" \
  "$H/work/radio-mode" > "$H/work/cloud.log" 2>&1 &
echo $! > "$H/work/cloud.pid"
for i in $(seq 1 60); do curl -s -o /dev/null "http://127.0.0.1:$ND_PORT/ping" && break; sleep 1; done
touch "$RUN/hub-calls.log" "$RUN/cloud-calls.log"

# First run of this Navidrome: its admin, then a scan of the library.
curl -s -o /dev/null -X POST -H 'Content-Type: application/json' \
  -d "{\"username\":\"$USER_PW\",\"password\":\"$USER_PW\"}" "http://127.0.0.1:$ND_PORT/auth/createAdmin"
SUB="u=$USER_PW&p=$USER_PW&v=1.16.1&c=ios-speed&f=json"
curl -s -o /dev/null "http://127.0.0.1:$ND_PORT/rest/startScan?$SUB"
for i in $(seq 1 180); do
  st=$(curl -s "http://127.0.0.1:$ND_PORT/rest/getScanStatus?$SUB")
  echo "$st" | grep -q '"scanning":false' && echo "$st" | grep -q '"count":[1-9]' && break
  sleep 1
done
say "music server ready: $(echo "$st" | grep -o '"count":[0-9]*')"

# --- the simulator: our own, made once ------------------------------------------------------------------------
UDID=$(xcrun simctl list devices -j | python3 -c "
import json,sys
d=json.load(sys.stdin)['devices']
print(next((x['udid'] for r in d.values() for x in r if x['name']=='$SIM_NAME' and x.get('isAvailable')), ''))")
if [ -z "$UDID" ]; then
  UDID=$(xcrun simctl create "$SIM_NAME" com.apple.CoreSimulator.SimDeviceType.iPhone-17 "$RUNTIME") || die "could not make the simulator"
fi
xcrun simctl boot "$UDID" 2>/dev/null
xcrun simctl bootstatus "$UDID" -b >/dev/null 2>&1 || die "simulator did not boot"
say "simulator $SIM_NAME ($UDID)"

# --- build -----------------------------------------------------------------------------------------------------
APP=$H/dd/Build/Products/Release-iphonesimulator/Amperfy.app
if [ $BUILD = 1 ]; then
  say "building Release with the probe from $REPO (a few minutes)"
  APP=$("$HERE/build.sh" "$REPO" "$H/dd" "${IOS_SPEED_SPM:-$H/spm}" "$RUN/build.log") || die "build failed"
fi
[ -d "$APP" ] || die "no app at $APP (run without --no-build)"
(cd "$REPO" && git log -1 --format='%h %s') > "$RUN/commit.txt" 2>/dev/null

# --- runs ------------------------------------------------------------------------------------------------------
sysctl -n hw.ncpu > "$RUN/cores.txt" 2>/dev/null
COMMON=(-perf.on YES -perf.port $CLOUD_PORT -perf.token ios-speed-standin)
# launch <label> <timeout-s> [args…]: one launch of the app, to the probe's result.
launch() {
  local label=$1 timeout=$2; shift 2
  xcrun simctl terminate "$UDID" $APP_ID >/dev/null 2>&1
  sleep 1
  local data; data=$(xcrun simctl get_app_container "$UDID" $APP_ID data) || die "app not installed"
  rm -f "$data/tmp/perf-probe.log" "$data/tmp/perf-result.json"
  # the Mac's load when the launch starts (one, five and fifteen minutes), read by the judge beside its time
  sysctl -n vm.loadavg | tr -d '{}' > "$RUN/$label.load" 2>/dev/null
  local t0; t0=$(python3 -c 'import time;print(f"{time.time():.3f}")')
  xcrun simctl launch "$UDID" $APP_ID "${COMMON[@]}" "$@" >/dev/null || die "launch failed"
  local i
  for i in $(seq 1 "$timeout"); do
    [ -f "$data/tmp/perf-result.json" ] && break
    sleep 1
  done
  sleep 1
  local t1; t1=$(python3 -c 'import time;print(f"{time.time():.3f}")')
  cp "$data/tmp/perf-probe.log" "$RUN/$label.probe.log" 2>/dev/null
  if [ -f "$data/tmp/perf-result.json" ]; then cp "$data/tmp/perf-result.json" "$RUN/$label.json"; else
    echo '{"error":"no result before the timeout"}' > "$RUN/$label.json"; fi
  awk -v a="$t0" -v b="$t1" '$1 >= a && $1 <= b' "$RUN/hub-calls.log" > "$RUN/$label.hub.log"
  awk -v a="$t0" -v b="$t1" '$1 >= a && $1 <= b' "$RUN/cloud-calls.log" > "$RUN/$label.cloud.log"
  xcrun simctl io "$UDID" screenshot "$RUN/$label.png" >/dev/null 2>&1
  say "  $label: $(python3 -c "import json;d=json.load(open('$RUN/$label.json'));print(', '.join(f'{k}={d[k]}' for k in ('firstFrameMs','homeLatePictures','scrollHitchMsPerS','error') if k in d))")"
}

say "installing fresh and signing in to the test server"
xcrun simctl terminate "$UDID" $APP_ID >/dev/null 2>&1
xcrun simctl uninstall "$UDID" $APP_ID >/dev/null 2>&1
# The keychain outlives an uninstall, and the app keeps its settings there: without this a run starts signed in as
# the last run left it, half-way through.
xcrun simctl keychain "$UDID" reset >/dev/null 2>&1 || die "could not reset the simulator keychain"
xcrun simctl install "$UDID" "$APP" || die "install failed"
xcrun simctl privacy "$UDID" grant all $APP_ID >/dev/null 2>&1
# The one launch that runs unlike the shipped app: it signs in, and with the probe build's streaming switch on it
# reads the test server's whole library into the phone's store (-perf.syncAll). Every later launch runs as shipped.
launch setup-signin 300 -perf.homeSeconds 10 -perf.streaming YES -cassette.serverMode YES -perf.syncAll YES \
  -cassette.debug.signIn noComputer \
  -cassette.debug.computerAppears "http://127.0.0.1:$FRONT_PORT|$USER_PW|$USER_PW"
# Every song recorded as on this phone, as if the computer had sent them (the files themselves are not needed).
launch setup-own 90 -perf.homeSeconds 10 -perf.ownAll YES
# open_screen <label> <screen> [args…]: one launch that opens a screen (OPEN_AFTER seconds after Home, 3 unless set)
# and scrolls it. IOS_SPEED_RECORD=1 keeps a recording
# of it (<label>.mov), for the before and after pictures a visible change goes to the founder with. Off by default:
# recording costs the Mac a little.
open_screen() {
  local label=$1 screen=$2; shift 2
  local rec=
  if [ -n "${IOS_SPEED_RECORD:-}" ]; then
    xcrun simctl io "$UDID" recordVideo --codec=h264 --force "$RUN/$label.mov" >/dev/null 2>&1 &
    rec=$!
  fi
  launch "$label" "${OPEN_SECS:-90}" -perf.homeSeconds "${OPEN_AFTER:-3}" -perf.screen "$screen" "$@"
  if [ -n "$rec" ]; then kill -INT "$rec" 2>/dev/null; wait "$rec" 2>/dev/null; fi
}
# Albums the first time it opens after the music lands (board #1573): the covers are still on their way from the
# computer, as after a first sync, or after albums arrived while the phone was in a pocket and the app was closed.
case " $SCREENS " in *" albums "*) open_screen screen-albums-new albums ;; esac
# Two launches that fetch Home's covers once and settle, like a phone used yesterday.
launch setup-warm1 60 -perf.homeSeconds 20
launch setup-warm2 60 -perf.homeSeconds 12

say "measuring"
for n in $(seq 1 "$RELAUNCHES"); do
  launch "relaunch$n" 60 -perf.homeSeconds 6
done
# The mix page opens a mix whose covers are on the phone but not in memory: one launch first puts them there.
case " $SCREENS " in *" mix "*) launch setup-mix 60 -perf.homeSeconds 3 -perf.screen mix -perf.mixSetup YES ;; esac
for s in $SCREENS; do
  open_screen "screen-$s" "$s"
done
# radio_mode <mode>: how the stand-in cloud answers the radio routes for the next launch (standin-cloud.py); none to
# go back to answering at once.
radio_mode() { if [ "$1" = none ]; then rm -f "$H/work/radio-mode"; else echo "$*" > "$H/work/radio-mode"; fi; }
# On now's cards (board #1573), each launch set up so that build 16's Radio code would break one rule: no line changes
# without motion, and no card trades what it said for another answer or back for its description.
#  - songended: Home heard each station's song 53 seconds before Radio opens, and the next read has the next song.
#  - namesnewer: Home heard a show, then the on-now names (read every 30 seconds) a song, and the next read has it.
#  - namesonly: Home's read failed, the names say a song, and the next read adds when the show ends.
case " $SCREENS " in *" radios "*)
  radio_mode cards song "$RANDOM"
  OPEN_AFTER=55 open_screen screen-radios-songended radios
  radio_mode cards show names "$RANDOM"
  OPEN_AFTER=34 open_screen screen-radios-namesnewer radios
  radio_mode cards fails names until "$RANDOM"
  OPEN_AFTER=10 open_screen screen-radios-namesonly radios
  radio_mode none ;;
esac
# The mix page when its cover's decode ahead runs late, as on a busy phone (board #1574): it still slides in with its
# cover, never an empty square.
case " $SCREENS " in *" mix "*) open_screen screen-mix-slow mix -perf.slowAhead 0.4 ;; esac
# Radio opened twenty seconds after Home read what's on, when every later read fails (board #1573): each On now card
# opens saying the song Home heard and keeps saying it. A failed read says nothing about what's on.
case " $SCREENS " in *" radios "*)
  radio_mode fail-after-first "$RANDOM"
  OPEN_AFTER=20 open_screen screen-radios-failread radios
  radio_mode none ;;
esac
# More On now cards (board #1573):
#  - stale: Radio opened on what Home heard, then away for a minute and back, when every later read fails. A song
#    past its window, or a show past its end, goes back to the station's description, with motion.
#  - samename: every station's network named as the station is, as KEXP's is. A card with no network line keeps its
#    words where they sit on any card (the catalog is read fresh so Home's read of it brings the names). The phone
#    keeps that catalog: the next launch, setup-radiocatalog, starts without it.
case " $SCREENS " in *" radios "*)
  radio_mode stale "$RANDOM"
  OPEN_AFTER=8 OPEN_SECS=150 open_screen screen-radios-stale radios -perf.radioAway 62
  radio_mode samename "$RANDOM"
  OPEN_AFTER=8 open_screen screen-radios-samename radios -perf.freshCatalog YES
  radio_mode none ;;
esac
# A phone that has never had the cloud's radio catalog, whose first read of it (Home's, two seconds in) fails: Radio,
# opened at five seconds, reads it again and draws from it (board #1573).
case " $SCREENS " in *" radios "*)
  radio_mode catalog-fail-first "$RANDOM"
  launch setup-radiocatalog 60 -perf.homeSeconds 5 -perf.screen radios -perf.freshCatalog YES
  radio_mode none ;;
esac
# Home visited five times in a quarter of a minute on a slow network (board #1573): Home reads ahead what's on at the
# On now stations, and it must ask each at most once however often Home appears, and nothing after Home has gone.
radio_mode slow
launch setup-homevisits 60 -perf.homeSeconds 1 -perf.homeVisits 5 -perf.refsFlood YES
radio_mode none
# The same visits in Offline Mode: nothing at all. Last, because the probe turns Offline Mode on in the phone's settings.
launch setup-offline 60 -perf.homeSeconds 1 -perf.homeVisits 3 -perf.offlineMode YES
xcrun simctl terminate "$UDID" $APP_ID >/dev/null 2>&1

python3 -I "$HERE/judge.py" "$RUN" "$HERE/budgets.json"
code=$?
ln -sfn "$RUN" "$H/runs/latest"
say "everything from this run: $RUN"
exit $code
