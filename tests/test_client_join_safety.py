"""Static control-flow gates supplemented by Windows COM/EXE execution tests."""
from pathlib import Path
import unittest

ROOT = Path(__file__).resolve().parents[1]

class JoinSafetyTests(unittest.TestCase):
    def test_lookup_after_expensive_local_preflight(self):
        source = (ROOT / 'scripts/launch-client.ps1').read_text(encoding='utf-8-sig')
        self.assertLess(source.index('$registered=Get-MoonSteamInstall'), source.index('$serverId=Resolve-MoonServer'))
        self.assertLess(source.index('$serverId=Resolve-MoonServer'), source.index('    Start-Process'))

    def test_owned_shortcut_checksum_has_no_argument_match_bypass(self):
        source = (ROOT / 'scripts/install-client.ps1').read_text(encoding='utf-8-sig')
        self.assertIn("if (-not $recorded) { throw 'That shortcut already exists and belongs to another application or was changed.' }", source)

if __name__ == '__main__':
    unittest.main()
