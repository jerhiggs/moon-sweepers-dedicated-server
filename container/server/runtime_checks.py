"""Fail-closed persistence checks and bounded in-container resource guard."""
import json
import os
from pathlib import Path
import shutil
import signal
import sys
import time

ROOT = Path('/data')

def final_save_ok(state):
    return (state.get('phase') == 'stopped' and state.get('save_pending') is False
            and state.get('save_failed') is False and state.get('world_bound') is True
            and isinstance(state.get('save_completed'), int) and state['save_completed'] > 0)

def resource_fault(free_bytes, unity_bytes, native_bytes):
    if free_bytes < 10 * 1024**3:
        return 'disk reserve'
    if max(unity_bytes, native_bytes) > 64 * 1024**2:
        return 'log size'
    return None

def read_state():
    return json.loads((ROOT / 'logs/moon-host-state.json').read_text())

def guard(parent):
    while True:
        time.sleep(5)
        files = [ROOT / 'logs' / n for n in ('unity-player.log', 'moon-host.log')]
        sizes = [p.stat().st_size if p.exists() else 0 for p in files]
        fault = resource_fault(shutil.disk_usage(ROOT).free, *sizes)
        if fault:
            print('Resource guard requesting graceful shutdown: ' + fault, flush=True)
            (ROOT / 'control/resource-fault').write_text(fault)
            os.kill(parent, signal.SIGTERM)
            return

def request_save():
    import fcntl
    control = ROOT / 'control'
    with (control / 'save.lock').open('a') as lock:
        fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        start = read_state()
        if not start.get('world_bound') or start.get('save_pending') or start.get('phase') in ('stopped', 'stopping'):
            raise RuntimeError('No idle bound world available for save')
        if time.time()*1000 - start['heartbeat_unix_ms'] > 15000:
            raise RuntimeError('Stale server heartbeat')
        count = start.get('save_completed', 0)
        temporary = control / '.save-request'
        temporary.write_text('save\n')
        temporary.replace(control / 'command')
        deadline = time.monotonic() + 95
        while time.monotonic() < deadline:
            time.sleep(.25)
            state = read_state()
            if state.get('save_failed'):
                raise RuntimeError(state.get('error', 'World save failed'))
            if state.get('save_completed', 0) > count:
                print('World save completed and acknowledged.')
                return
        raise RuntimeError('No completed world save before deadline')

if __name__ == '__main__':
    if sys.argv[1:] and sys.argv[1] == 'save':
        request_save()
    elif sys.argv[1:] and sys.argv[1] == 'guard':
        guard(int(sys.argv[2]))
    else:
        try:
            ok = final_save_ok(read_state()) and not (ROOT / 'control/resource-fault').exists()
        except (OSError, ValueError, TypeError):
            ok = False
        if not ok:
            print('No confirmed final world save or resource guard tripped.', file=sys.stderr)
        sys.exit(0 if ok else 74)
