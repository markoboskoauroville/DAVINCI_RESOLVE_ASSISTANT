"""e16_clip.py: the levels of the audio clips under the playhead on tracks 1 to 16, read or (with steps) changed.
Run by the app through the router (POST /run, file): args = steps as "track:dB,track:=dB" (or empty), number of this call, number
of a call whose end is unknown (0 = none), how many tracks to read. Nothing is selected, the playhead is never moved. The new level = the level
Resolve has at this moment + the dB asked for ("=dB": that level itself, a press of the knob), kept inside -100 ... +30.

A CALL WITH STEPS TOUCHES ONLY THE TRACKS IN IT (29.12.2026: while Resolve plays each question to it costs milliseconds, and all 16
tracks at each turn made a turn 0.6 to 1 s late). A call without steps is the look for the rings: 16 = all of them; less (while it
plays) = so many in turn, and every track whose clip border the playhead has crossed since.

result = {"tl": timeline id, "count": audio tracks (16 at most), "frame", "rate", "drop": drop frame, "end": the frame after the last (a look only),
"levels": {"track": level, None = no clip} of the tracks that were read, "landed": tracks or None, "refused": tracks}

Before levels are set, the call's number and each track's clip and target are written to INTENT. When Resolve did not answer (it
plays on Edit, Cut or Color) the router kills the call, and nobody knows which levels still arrived: the next call names it as
`check` and gets the tracks that did in "landed", so a turn is never lost and never counted twice."""
import json
import math
import os
import re
import sys
import time
import types

INTENT = os.path.expanduser('~/.config/resolve-e16-intent.json')
# what lives in the router's worker between calls: the clip under the playhead of each track with its borders
C = sys.modules.setdefault('_mantra_e16_held', types.ModuleType('_mantra_e16_held'))
if not hasattr(C, 'held'):
    C.tl, C.held, C.rate, C.rate_at, C.turn = None, {}, 25.0, 0.0, 0


def frame_of(tc, rate):
    """a timecode as the frame number GetStart() counts in, drop frame too"""
    h, m, s, f = [int(x) for x in re.split('[:;.]', tc)]
    fps = int(round(rate))
    n = ((h * 60 + m) * 60 + s) * fps + f
    if ';' in tc:
        drop, minutes = fps // 15, h * 60 + m
        n -= drop * (minutes - minutes // 10)
    return n


def rate_of(tl):
    r = re.match(r'[\d.]+', str(tl.GetSetting('timelineFrameRate')))
    return float(r.group(0)) if r else 25.0


def level(item):
    p = item.GetProperties() or {}
    return p.get('AudioVolume')


def under(tl, track, frame):
    """the clip under the playhead and its level. The clip of the last call is taken when it still has the borders it had; else it is
    searched by halves, never by reading every clip of the track."""
    item, a, b = C.held.get(track, (None, 0, 0))
    if item and a <= frame < b and item.GetStart() == a and item.GetEnd() == b:
        v = level(item)
        if v is not None:
            return item, v
    items = tl.GetItemListInTrack('audio', track) or []
    lo, hi = 0, len(items)                                      # lo becomes the number of items that begin at or before the playhead
    while lo < hi:
        mid = (lo + hi) // 2
        if items[mid].GetStart() <= frame:
            lo = mid + 1
        else:
            hi = mid
    before = -math.inf
    for i in reversed(items[max(0, lo - 3):lo]):                # a cross fade is an item of the track too, without a level, and lies over the clips it joins
        a, b = i.GetStart(), i.GetEnd()
        if frame < b:
            v = level(i)
            if v is not None:
                C.held[track] = (i, a, b)
                return i, v
        else:
            before = max(before, b)
    C.held[track] = (None, before, items[lo].GetStart() if lo < len(items) else math.inf)     # a gap, and where it ends
    return None, None


def landed(tl, check):
    """the tracks of call `check` whose clip has the level that was asked for"""
    try:
        with open(INTENT) as fh:
            was = json.load(fh)
    except (OSError, ValueError):
        return []
    if was.get('seq') != check:
        return []
    out = []
    for n, (clip, target) in ((int(n), v) for n, v in was['tracks'].items()):
        if n > tl.GetTrackCount('audio'):
            continue
        item = next((i for i in tl.GetItemListInTrack('audio', n) or [] if i.GetUniqueId() == clip), None)
        now = level(item) if item else None
        if now is not None and abs(now - target) < 0.005:
            out.append(n)
    return out


def main(steps, seq, check, look):
    tl = project.GetCurrentTimeline() if project else None      # noqa: F821  project is given by the router
    if not tl:
        return {'tl': None, 'count': 0, 'frame': None, 'levels': {}, 'landed': None, 'refused': []}
    uid = tl.GetUniqueId()
    if uid != C.tl or time.time() - C.rate_at > 5:
        if uid != C.tl:
            C.tl, C.held = uid, {}
        C.rate, C.rate_at = rate_of(tl), time.time()
    count = min(16, tl.GetTrackCount('audio'))
    add = {int(n): dB for n, dB in (s.split(':') for s in steps.split(',') if s)}
    out = {'tl': uid, 'count': count, 'landed': landed(tl, check) if check > 0 else None, 'refused': []}
    tc = tl.GetCurrentTimecode()
    frame = frame_of(tc, C.rate)
    out.update(frame=frame, rate=C.rate, drop=';' in tc)
    if add:
        tracks = [n for n in add if n <= count]
    else:
        out['end'] = tl.GetEndFrame()
        turn = {(C.turn + k) % count + 1 for k in range(min(look, count))}
        C.turn = (C.turn + look) % count if count else 0
        tracks = [n for n in range(1, count + 1) if n in turn or n not in C.held or not C.held[n][1] <= frame < C.held[n][2]]
    found = {n: under(tl, n, frame) for n in tracks}

    todo = {n: (found[n][0], round(max(-100.0, min(30.0, float(dB[1:]) if dB[0] == '=' else found[n][1] + float(dB))), 3))
            for n, dB in add.items() if n in found and found[n][0] is not None}
    if todo:
        with open(INTENT + '.tmp', 'w') as fh:
            json.dump({'seq': seq, 'tracks': {n: (i.GetUniqueId(), target) for n, (i, target) in todo.items()}}, fh)
        os.replace(INTENT + '.tmp', INTENT)
    for n, (item, target) in todo.items():
        if target == found[n][1]:
            continue
        if item.SetProperties({'AudioVolume': target}):
            found[n] = (item, target)
        else:
            out['refused'].append(n)
    out['levels'] = {str(n): v for n, (_, v) in found.items()}
    return out


result = main(sys.argv[1], int(sys.argv[2]), int(sys.argv[3]), int(sys.argv[4]) if len(sys.argv) > 4 else 16)
