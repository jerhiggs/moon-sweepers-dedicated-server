import unittest
from pathlib import Path
import runpy
ROOT=Path(__file__).resolve().parents[1]
class FixedServerTests(unittest.TestCase):
    def test_fixed_current_default_and_visible_warning(self):
        ui=(ROOT/'installer/client-setup.ps1').read_text()
        self.assertIn("$server.Text='90299529284046859'",ui)
        self.assertIn('FIXED SERVER',ui)
        self.assertIn('restart',ui.lower())
        for f in ['installer/client-setup.ps1','scripts/launch-client.ps1','scripts/client-transaction.ps1']:
            s=(ROOT/f).read_text()
            self.assertNotIn('https://moonsweepers',s)
            self.assertNotIn('Invoke-WebRequest',s)
    def test_owned_shortcut_requires_recorded_checksum(self):
        s=(ROOT/'scripts/install-client.ps1').read_text(encoding='utf-8-sig')
        self.assertIn("if (-not $recorded) { throw 'That shortcut already exists and belongs to another application or was changed.' }",s)
    def test_fixed_artifact_filename(self):
        s=(ROOT/'scripts/build-client-setup.py').read_text()
        self.assertIn('MoonSweepers-FixedServer-Setup.exe',s)
        self.assertNotIn('MoonSweepers-Client-Setup.exe',s)
if __name__=='__main__': unittest.main()
