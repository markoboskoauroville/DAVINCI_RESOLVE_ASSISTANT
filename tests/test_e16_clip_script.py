"""scripts/e16_clip.py against a made-up timeline, no Resolve: cross fades, drop frame, the call whose end is unknown,
and what a turn and a look of the rings may touch (29.12.2026: a turn reads its own track only)."""
import os
import sys
import tempfile

SRC = open(os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', 'scripts', 'e16_clip.py')).read()


TOUCHED = []                                                    # the tracks the script asked Resolve about, in order


class Item:
    def __init__(self, a, b, name, level=None):
        self.a, self.b, self.name, self.p = a, b, name, {'TransitionType': 'Cross Fade 0 dB'} if level is None else {'AudioVolume': level}
    GetStart = lambda s: s.a
    GetEnd = lambda s: s.b
    GetName = GetUniqueId = lambda s: s.name
    GetProperties = lambda s: dict(s.p)
    def SetProperties(self, p):
        self.p.update(p)
        return True


class Timeline:
    """tracks: the items of audio track 1, 2, ..."""
    def __init__(self, tracks, tc, rate='25'):
        self.tracks, self.tc, self.rate = tracks, tc, rate
        Timeline.made = getattr(Timeline, 'made', 0) + 1
        self.uid = 'timeline %d' % Timeline.made              # never the number of one that is gone
    GetTrackCount = lambda s, k: len(s.tracks)
    GetUniqueId = lambda s: s.uid
    def GetItemListInTrack(self, k, n):
        TOUCHED.append(n)
        return list(self.tracks[n - 1])
    GetSetting = lambda s, k: s.rate
    GetCurrentTimecode = lambda s: s.tc
    GetStartFrame = lambda s: 0
    GetEndFrame = lambda s: 200
    def SetCurrentTimecode(self, tc):
        self.tc = tc
        self.sets = getattr(self, 'sets', 0) + 1
        return True
    GetCurrentTimeline = lambda s: s                            # its own project too


home = tempfile.mkdtemp()
os.makedirs(home + '/.config')
os.environ['HOME'] = home


def raw(tl, steps='', seq=1, check=0, look=16):
    sys.argv = ['x', steps, str(seq), str(check), str(look)]
    g = {'project': tl}
    exec(compile(SRC, 'e16_clip.py', 'exec'), g)
    return g['result']


def call(tl, steps='', seq=1, check=0):
    """the call, and the levels of all tracks after it as a list (a turn answers for its own tracks only)"""
    r = raw(tl, steps, seq, check)
    seen = r['levels'] if not steps else dict(raw(tl)['levels'], **r['levels'])
    r['levels'] = [seen[str(n)] for n in range(1, r['count'] + 1)]
    return r


# a fade of 20 frames over the cut at 100, listed between the two clips as Resolve does
one, fade, two = Item(0, 100, 'one', -5.0), Item(90, 110, 'fade'), Item(100, 200, 'two', -8.0)
t = Timeline([[one, fade, two]], '00:00:04:05')                 # frame 105: under the fade, in clip two
assert call(t, '1:0.3')['levels'] == [-7.7]
t.tc = '00:00:03:20'                                            # frame 95: under the fade, in clip one
assert call(t)['levels'] == [-5.0]
t.tc = '00:00:08:00'
assert call(t, '1:1')['levels'] == [None] and two.p['AudioVolume'] == -7.7

# drop frame: 00:01:00;02 is frame 1800, 00:10:00;00 is frame 17982
for tc, f in (('00:01:00;02', 1800), ('00:10:00;00', 17982)):
    assert call(Timeline([[]], tc, '29.97 DF'))['frame'] == f

# six tracks, a gap on track 3: every track alone, two at once, tracks that are not there
six = [Item(0, 100, 'c%d' % n, -20.0) for n in range(1, 7)]
t = Timeline([[c] if n != 2 else [] for n, c in enumerate(six)], '00:00:01:00')
now = lambda: [c.p['AudioVolume'] for c in six]
assert call(t)['levels'] == [-20.0, -20.0, None, -20.0, -20.0, -20.0]
for n in range(1, 17):
    was = now()
    r = call(t, '%d:0.5' % n)
    assert [i + 1 for i, (a, b) in enumerate(zip(was, now())) if a != b] == ([n] if n in (1, 2, 4, 5, 6) else []), n
    assert len(r['levels']) == 6 and r['levels'] == [v if i != 2 else None for i, v in enumerate(now())]
assert call(t, '2:-1.5,6:2')['levels'] == [-19.5, -21.0, None, -19.5, -19.5, -17.5]
assert call(t, '1:99,2:-99')['levels'][:2] == [30.0, -100.0]

# a press of a knob: "=0.0" sets the level itself; no clip (3) and no track (9) = nothing
six[0].p['AudioVolume'] = -33.3
assert call(t, '1:=0.0,2:0.5,3:=0.0,9:=0.0', seq=5)['levels'] == [0.0, -99.5, None, -19.5, -19.5, -17.5]
assert sorted(call(t, check=5)['landed']) == [1, 2]
assert call(t, '1:=0.0', seq=6)['levels'][0] == 0.0 and call(t, check=6)['landed'] == [1]
assert call(t, '1:=-0.3')['levels'][0] == -0.3

# more than 16 tracks: the E16 has 16 knobs
assert len(call(Timeline([[Item(0, 100, 'x', 0.0)]] * 20, '00:00:01:00'))['levels']) == 16

# the call whose end is unknown: each track by itself landed or not
for c in six:
    c.p['AudioVolume'] = -10.0
call(t, '1:2,4:3,6:-1', seq=7)
six[3].p['AudioVolume'] = -10.0                                 # as if the call was killed between two sets
assert sorted(call(t, check=7)['landed']) == [1, 6]
assert call(t, check=99)['landed'] == [] and call(t)['landed'] is None
# at the end of the range nothing is set, and that counts as landed: the turn is not kept for ever
six[0].p['AudioVolume'] = 30.0
call(t, '1:1', seq=8)
assert call(t, check=8)['landed'] == [1]

# one track refuses: the others still get theirs
six[0].p['AudioVolume'] = -10.0
six[0].SetProperties = lambda p: False
r = call(t, '1:1,2:1')
assert (r['levels'][0], r['levels'][1], r['refused']) == (-10.0, -9.0, [1]), r
assert raw(None)['levels'] == {}

# the playhead is his: no call ever moves it (knob 16 sends J K L since v36)
t = Timeline([[Item(0, 100, 'a', -3.0)]], '00:00:03:24')
call(t); call(t, '1:1')
assert t.tc == '00:00:03:24' and not hasattr(t, 'sets') and 'SetCurrentTimecode' not in SRC

# what the timecode on the E16's screen counts with; a timeline without audio has its own rate too
r = call(Timeline([[]], '00:01:00;02', '29.97 DF'))
assert (r['frame'], r['rate'], r['drop'], r['end']) == (1800, 29.97, True, 200), r
r = call(Timeline([], '00:00:01:00', '24'))
assert (r['frame'], r['rate'], r['drop']) == (24, 24.0, False), r

# A TURN TOUCHES ITS OWN TRACK ONLY, and with a long track it does not read every clip
class Clip(Item):
    asked = 0
    def GetStart(self):
        Clip.asked += 1
        return self.a
    def GetEnd(self):
        Clip.asked += 1
        return self.b


many = [[Clip(i * 10, i * 10 + 10, 't%d c%d' % (n, i), -20.0) for i in range(500)] for n in range(1, 17)]
t = Timeline(many, '00:00:40:05')                               # frame 1005: clip 100 of each track
raw(t)
del TOUCHED[:]
r = raw(t, '3:0.5')
assert list(r['levels'].items()) == [('3', -19.5)] and r['count'] == 16 and many[2][100].p['AudioVolume'] == -19.5
assert set(TOUCHED) <= {3}, 'a turn on track 3 read the tracks %s' % sorted(set(TOUCHED))
t.tc = '00:01:20:05'                                            # frame 2005: the playhead is on another clip
Clip.asked = 0
assert raw(t, '3:0.5')['levels'] == {'3': -19.5} and many[2][200].p['AudioVolume'] == -19.5 and many[2][100].p['AudioVolume'] == -19.5
assert set(TOUCHED) <= {3} and Clip.asked < 40, 'a turn asked %d times for a start or an end' % Clip.asked

# the clip under the playhead was changed by his hand since the last call: a cut, a deletion, a clip in its place
a = Item(0, 100, 'a', -3.0)
t = Timeline([[a]], '00:00:02:10')                              # frame 60
raw(t)
a.b, b = 50, Item(50, 100, 'b', -9.0)                           # cut at 50
t.tracks[0].append(b)
assert raw(t, '1:1')['levels'] == {'1': -8.0} and a.p['AudioVolume'] == -3.0
b.GetStart = lambda: None                                       # deleted: Resolve answers None for it
t.tracks[0] = [a]
assert raw(t, '1:1')['levels'] == {'1': None}
t.tracks[0] = [a, Item(50, 100, 'c', -4.0)]
assert raw(t, '1:1')['levels'] == {'1': -3.0}

# the rings while it plays: a few tracks a call, in turn, all 16 after four calls; a crossed border is told at once
t = Timeline([[Item(0, 100, 'x%d' % n, -float(n)), Item(100, 200, 'y%d' % n, float(n))] for n in range(1, 17)], '00:00:01:00')
assert len(raw(t, look=4)['levels']) == 16, 'a timeline not seen before is read whole'
seen = [set(raw(t, look=4)['levels']) for _ in range(4)]
assert [len(x) for x in seen] == [4] * 4 and set().union(*seen) == {str(n) for n in range(1, 17)}, seen
t.tc = '00:00:05:00'                                            # frame 125: the second clip of every track
assert raw(t, look=4)['levels'] == {str(n): float(n) for n in range(1, 17)}
assert len(raw(t, look=4)['levels']) == 4

print('script: ALL PASSED')
