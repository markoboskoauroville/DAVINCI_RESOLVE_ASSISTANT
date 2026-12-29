#!/usr/bin/env python3
"""The router's queue while Resolve is silent (29.12.2026: 149 calls stood in line, each waiting for a probe of its own).
No Resolve, no port of the real router: a made-up worker behind the real Router and Door.

1. one failed probe answers BUSY to everyone in line, not one caller per probe;
2. a call whose sender has hung up never runs later (an old page switch must not come minutes afterwards)."""
import importlib.util
import json
import os
import socket
import sys
import threading
import time
import urllib.error
import urllib.request

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.dont_write_bytecode = True
spec = importlib.util.spec_from_file_location('router', os.path.join(ROOT, 'scripts', 'resolve_router.py'))
rr = importlib.util.module_from_spec(spec)
spec.loader.exec_module(rr)
rr.log = lambda text: None                                      # never the real log
rr.resolve_running = lambda: True
rr.LOOK = 60                                                    # no idle looks: only what the callers cause

silent, ran = threading.Event(), []
PROBE_TAKES = 0.5


def call(job, timeout):
    if silent.is_set():
        time.sleep(PROBE_TAKES)
        return None
    if job['kind'] == 'page':
        return {'ok': True, 'result': 'fairlight'}
    ran.append(job['code'])
    time.sleep(0.6 if job['code'] == 'slow' else 0)
    return {'ok': True, 'result': 1, 'seconds': 0}


rr.R.call = call
rr.R.sync_playback_rate = lambda: None
srv = rr.ThreadingHTTPServer(('127.0.0.1', 0), rr.Door)
PORT = srv.server_address[1]
threading.Thread(target=srv.serve_forever, daemon=True).start()
threading.Thread(target=rr.R.dispatch, daemon=True).start()


def post(code, out, limit=None):
    t = time.time()
    job = {'who': 'test', 'code': code}
    if limit is not None:
        job['fresh'] = limit
    req = urllib.request.Request('http://127.0.0.1:%d/run' % PORT, json.dumps(job).encode())
    try:
        s = urllib.request.urlopen(req, timeout=30).status
    except urllib.error.HTTPError as e:
        s = e.code
    out.append((s, time.time() - t))


# 1. eight callers at once, Resolve silent
silent.set()
got = []
ts = [threading.Thread(target=post, args=('n%d' % i, got)) for i in range(8)]
for t in ts:
    t.start()
    time.sleep(0.02)                                            # not all in one instant: the socket's own line holds 5
[t.join() for t in ts]
slowest = max(s for _, s in got)
print('8 callers, codes %s, slowest %.2f s' % (sorted(c for c, _ in got), slowest))
one = [c for c, _ in got] == [503] * 8 and slowest < 3 * PROBE_TAKES

# 2. a caller hangs up while it stands in line behind a slow call
silent.clear()
time.sleep(rr.PROBE_GAP + 0.1)
rest = []
first = threading.Thread(target=post, args=('slow', rest))
first.start()
time.sleep(0.2)
body = json.dumps({'who': 'test', 'code': 'given up'}).encode()
s = socket.create_connection(('127.0.0.1', PORT))
s.sendall(b'POST /run HTTP/1.1\r\nHost: x\r\nContent-Length: %d\r\n\r\n' % len(body) + body)
time.sleep(0.1)
s.close()
post('after', rest)
first.join()
print('ran:', ran)
two = ran == ['slow', 'after'] and [c for c, _ in rest] == [200, 200]

# 3. a knob turn that waited longer than its limit is dropped, a fresh one runs (29.12.2026: turns landed half an hour late)
time.sleep(rr.PROBE_GAP + 0.1)
del ran[:]
late, fresh, said = [], [], []
rr.log = said.append
first = threading.Thread(target=post, args=('slow', []))
first.start()
time.sleep(0.2)
old = threading.Thread(target=post, args=('too old', late, 0.1))
old.start()
time.sleep(0.05)
post('fresh', fresh, 30)
old.join()
first.join()
print('ran:', ran, ' late:', [c for c, _ in late])
three = ran == ['slow', 'fresh'] and [c for c, _ in late] == [410] and [c for c, _ in fresh] == [200] and any('dropped' in t for t in said)
print('one failed probe answers all:', 'PASS' if one else 'FAIL')
print('a call given up never runs:', 'PASS' if two else 'FAIL')
print('a call that waited too long is dropped:', 'PASS' if three else 'FAIL')
sys.exit(0 if one and two and three else 1)
