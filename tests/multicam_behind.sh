#!/bin/bash
# multicam_behind.sh (28.12.2026): with another app in front G1..G5 are lit, and a press brings Resolve to the front, switches
# the camera, and Resolve stays in front. Marko: "forcefully bring DaVinci Resolve in the foreground, press the action, and
# then keep DaVinci Resolve in foreground." A stand-in window on the built-in display holds the front before each press,
# 30 s at most. Only in his test project and timeline (his word), asked of the API before every press: anything else = no press.
# A press enters where the keyboard's own report does (G815 Lights v46, notification community.auroville.g815lights.gkey).
cd "$(dirname "$0")/.." || exit 2
[ -n "$MC_OUT" ] && exec > >(tee "$MC_OUT") 2>&1      # the whole answer kept in a file too
PROJECT="MulticamTest"; TIMELINE="MULLTICAM TEST"; RESOLVE=com.blackmagic-design.DaVinciResolve
COLOURS='["ff0000", "ff0000", "ffc800", "00ff00", "00ff00"]'; LOG=~/.config/resolve-assistant.log
T=$(mktemp -d); BAD=0; WIN=""
swiftc -O -o "$T/standin" tests/standin.swift 2>"$T/err" || { cat "$T/err"; exit 2; }
say() { if [ "$1" = 0 ]; then echo "ok    $2"; else echo "FAIL  $2"; BAD=$((BAD+1)); fi; }
api() { python3 -I - "$1" <<'P'
import json, sys, urllib.request
pre = """t=project.GetCurrentTimeline(); i=t.GetCurrentVideoItem(); n=int(round(float(t.GetSetting('timelineFrameRate'))))
tc=lambda f: '%02d:%02d:%02d:%02d' % (f//n//3600, f//n//60%60, f//n%60, f%n)
at=lambda s: sum(int(x)*m for x,m in zip(s.split(':'),(n*3600,n*60,n,1)))
"""
r = urllib.request.Request("http://127.0.0.1:8940/run", json.dumps({"who": "multicam-test", "timeout": 8, "code": pre + sys.argv[1]}).encode(), {"Content-Type": "application/json"})
try: print(json.load(urllib.request.urlopen(r, timeout=12)).get("result"))
except Exception as e: print("no answer:", e)
P
}
START=""
stop() {
  [ -n "$START" ] && [ "$(names)" = "$PROJECT|$TIMELINE" ] && api "t.SetCurrentTimecode('$START')" >/dev/null
  [ -n "$WIN" ] && { echo quit >&3; exec 3>&-; sleep 0.4; }; rm -rf "$T"
}
trap stop EXIT
names() { api 'result=project.GetName()+"|"+t.GetName()'; }
mine() { [ "$(names)" = "$PROJECT|$TIMELINE" ] || { echo "STOP: not his test project and timeline (or it plays), nothing pressed"; exit 2; }; }
lights() { curl -s -m 3 127.0.0.1:8877/status | python3 -I -c 'import json,sys; print(json.dumps(json.load(sys.stdin).get("g_keys")))'; }
angle() { api 'result=i.GetName().split(" - ")[-1] if i else None'; }
clips() { api 'result=len(t.GetItemListInTrack("video",1))'; }
ask() { local n; n=$(wc -l <"$T/out"); echo "$1" >&3; for _ in $(seq 80); do [ "$(wc -l <"$T/out")" -gt "$n" ] && break; sleep 0.05; done; tail -1 "$T/out"; }
press() { # key, name
  mine; [ "$(ask front)" = ready ] || say 1 "$2: the stand-in is in front"
  R=$(ask "press $1"); echo "      $R; $(tail -1 "$LOG" | cut -d' ' -f3-)"
  [[ "$R" == from\ standin\ * && "$R" == *" changes 1 then $RESOLVE top $RESOLVE" ]]; say $? "$2: Resolve came to the front and stays, 2 s later"
}

mine
for i in $(seq 60); do [ "$("$T/standin" idle)" -ge 3 ] && break; [ "$i" = 60 ] && { echo "STOP: he is at the keys"; exit 2; }; sleep 1; done
START=$(api 'result=t.GetCurrentTimecode()')
api 'L=max(t.GetItemListInTrack("video",1), key=lambda x: x.GetDuration()); t.SetCurrentTimecode(tc(int(L.GetStart())+n))' >/dev/null    # his longest clip
mkfifo "$T/in"; "$T/standin" window 30 <"$T/in" >"$T/out" & WIN=$!; exec 3>"$T/in"
for _ in $(seq 40); do [ -s "$T/out" ] && break; sleep 0.1; done
[ "$(tail -1 "$T/out")" = ready ]; say $? "the stand-in window is in front"
sleep 1; [ "$(lights)" = "$COLOURS" ]; say $? "lights with the stand-in in front: $(lights)"
C0=$(clips)
for step in "5 Angle s75" "4 Angle s66" "2 Angle s75" "1 Angle s66"; do
  k=${step%% *}
  [ "$k" -le 2 ] && api 't.SetCurrentTimecode(tc(at(t.GetCurrentTimecode())+n))' >/dev/null
  press "$k" "G$k"; got=$(angle); [ "$got" = "${step#* }" ]; say $? "G$k: the clip at the playhead is '$got', wanted '${step#* }'"
done
C1=$(clips); [ "$C1" = $((C0+2)) ]; say $? "G2 and G1 cut: $C0 clips before, $C1 after"
# playback: Resolve is in front now; start it, the stand-in takes the front, G5
mine; t0=$(api 'result=t.GetCurrentTimecode()'); "$T/standin" key L; sleep 0.3
[ "$(ask front)" = ready ]; say $? "playing: the stand-in is in front"
R=$(ask "press 5"); echo "      $R; $(tail -1 "$LOG" | cut -d' ' -f3-)"
[[ "$R" == *" then $RESOLVE top $RESOLVE" ]]; say $? "playing, G5: Resolve came to the front and stays"
"$T/standin" key K; sleep 0.4; got=$(angle); t1=$(api 'result=t.GetCurrentTimecode()')
[ "$t0" != "$t1" ]; say $? "it played: $t0 to $t1"
[ "$got" = "Angle s75" ]; say $? "playing, G5: the clip is '$got', wanted 'Angle s75'"
[ "$(lights)" = "$COLOURS" ]; say $? "lights at the end: $(lights)"
[ $BAD = 0 ] && echo "ALL GREEN" || echo "$BAD FAILED"
[ $BAD = 0 ]
