"""Private owned-game integration test; execute INSIDE disposable server only.
Never use on an original save. Success is not multiplayer acceptance.
"""
import hashlib
import json
from pathlib import Path
import sys
import time

root = Path('/data')
state_path = root / 'logs/moon-host-state.json'
log_path = root / 'logs/moon-host.log'
slot = root / 'wineprefix/drive_c/users/moon/AppData/LocalLow/DragDropGames/MoonSweepers/MoonSessions/slot-1'

def snapshot():
    return {str(p.relative_to(slot)): {'bytes': p.stat().st_size, 'sha256': hashlib.sha256(p.read_bytes()).hexdigest()}
            for p in sorted(slot.rglob('*')) if p.is_file()}

def state():
    return json.loads(state_path.read_text())

if '--check-last' in sys.argv:
    s = state()
    assert s['save_failed'] is False, 'Real world save failed: ' + s['error']
    assert 'World save completed successfully' in log_path.read_text(), 'No completed save evidence'
    print('PASS confirmed save')
    raise SystemExit(0)

end = time.monotonic() + 180
while time.monotonic() < end:
    try:
        s = state()
        if s.get('ready') and s.get('world_bound'):
            break
    except (OSError, ValueError):
        pass
    time.sleep(.5)
else:
    raise AssertionError('No ready world within 180 seconds')

before = snapshot()
results = []
for number in range(3):
    offset = log_path.stat().st_size
    command = root / 'control/.integration-command'
    command.write_text('save\n')
    command.replace(root / 'control/command')
    end = time.monotonic() + 95
    while time.monotonic() < end:
        s = state()
        assert not s['save_failed'], 'Real world save failed: ' + s['error']
        with log_path.open() as stream:
            stream.seek(offset)
            log = stream.read()
        if 'World save completed successfully' in log:
            results.append({'save': number + 1, 'state': s, 'files': snapshot()})
            break
        time.sleep(.25)
    else:
        raise AssertionError('Save never positively completed')
    time.sleep(2)
report = {'before': before, 'saves': results, 'authenticated_players': state()['authenticated_players'],
          'multiplayer_tested': False, 'unity_log_bytes': (root / 'logs/unity-player.log').stat().st_size}
(root / 'evidence').mkdir(exist_ok=True)
(root / 'evidence/runtime-save.json').write_text(json.dumps(report, indent=2))
print(json.dumps({'confirmed_saves': len(results), 'files': len(before), 'unity_log_bytes': report['unity_log_bytes'], 'multiplayer_tested': False}))
