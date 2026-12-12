"""Bounded private owned-game smoke; no client/multiplayer claim."""
import json
from pathlib import Path
import subprocess
import time

samples=[]
end=time.monotonic()+600
while time.monotonic()<end:
    subprocess.run(['/opt/moon/bin/entrypoint','save'],check=True,timeout=100)
    state=json.loads(Path('/data/logs/moon-host-state.json').read_text())
    assert state['ready'] and not state['save_failed']
    sample={'time':time.time(),'state':state,'memory_bytes':int(Path('/sys/fs/cgroup/memory.current').read_text()),
            'unity_log_bytes':Path('/data/logs/unity-player.log').stat().st_size}
    samples.append(sample)
    Path('/data/evidence/soak.json').write_text(json.dumps(samples,indent=2))
    assert sample['unity_log_bytes']<5*1024**2
    assert sample['memory_bytes']<5*1024**3
    print(json.dumps({'sample':len(samples),'memory_bytes':sample['memory_bytes'],'unity_log_bytes':sample['unity_log_bytes'],'save_completed':state['save_completed']}),flush=True)
    time.sleep(60)
print('PASS bounded 10-minute save/idle soak; zero client claims',flush=True)
