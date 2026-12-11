"""Runs every test in this folder and says which passed. Usage: run_all.py"""
import subprocess, sys, time
from pathlib import Path
HERE = Path(__file__).resolve().parent
bad = []
for t in ['sound.py', 'ui.py', 'scryfall.py', 'pictures.py', 'preload.py', 'package.py', 'effects.py', 'modes.py', 'play.py', 'soak.py']:
    t0 = time.time(); r = subprocess.run([sys.executable, str(HERE / t)], capture_output=True, text=True)
    lines = [l for l in r.stdout.splitlines() if l.startswith('==') or 'FAIL' in l]
    print('\n'.join(lines[-12:]) or r.stderr[-600:], f'({round(time.time() - t0)} s)')
    if r.returncode:
        bad.append(t)
print('\nALL PASSED' if not bad else '\nFAILED: ' + ', '.join(bad))
sys.exit(1 if bad else 0)
