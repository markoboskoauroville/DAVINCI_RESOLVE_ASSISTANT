#!/usr/bin/env python3
"""The app writes nothing into its own bundle (v45): a __pycache__ there breaks the code seal.
Runs a copy of scripts/ the way the app and outside tools run it, without PYTHONDONTWRITEBYTECODE in the
environment, then looks for new files. Does not talk to Resolve."""
import glob
import os
import shutil
import subprocess
import sys
import tempfile

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
ENV = {k: v for k, v in os.environ.items() if k not in ('PYTHONDONTWRITEBYTECODE', 'PYTHONPYCACHEPREFIX')}
bad = []


def caches(folder):
    return sorted(os.path.relpath(p, folder) for p in glob.glob(folder + '/**/*.pyc', recursive=True))


# 1. the router started by anyone (outside the app too) asks pages_helper for the pages
with tempfile.TemporaryDirectory() as t:
    s = shutil.copytree(ROOT + '/scripts', t + '/scripts', ignore=shutil.ignore_patterns('__pycache__'))
    code = "import runpy,sys; runpy.run_path(sys.argv[1], run_name='probe')['enabled_pages']()"
    subprocess.run([sys.executable, '-c', code, s + '/resolve_router.py'], env=ENV, check=True, timeout=60)
    if caches(s):
        bad.append('router: %s' % caches(s))

# 2. every other script that imports a neighbour switches bytecode off before the import
for name in ('Balancing Grading Exporting Automatic.py', 'Project Backup.py', 'check.py'):
    text = open(os.path.join(ROOT, 'scripts', name)).read()
    off = text.find('sys.dont_write_bytecode = True')
    imp = text.find('from steps import step, say', text.find('sys.path.insert'))
    if off < 0 or off > imp:
        bad.append(name + ': imports steps with bytecode on')

# 3. the app's own starts: every Python it launches inherits the switch
if 'setenv("PYTHONDONTWRITEBYTECODE", "1", 1)' not in open(ROOT + '/app/Common.swift').read():
    bad.append('app/Common.swift: PYTHONDONTWRITEBYTECODE not set for the children')

print('\n'.join('FAIL ' + b for b in bad) or 'OK the scripts write nothing beside themselves')
sys.exit(1 if bad else 0)
