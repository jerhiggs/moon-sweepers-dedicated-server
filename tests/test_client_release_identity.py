"""Narrow release identity checks; not client runtime or gameplay acceptance."""
from pathlib import Path
import runpy
import unittest

ROOT = Path(__file__).resolve().parents[1]
GAME_HASH = '900ec63617214d282f0c6d932d75953f6b0a06b4390816268a896054ca6077c7'
DLL_HASH = '37cc1e38164c87cb645f5e1b8689ff9dc27aafb0f207e95419079923f6f6c61c'


class ReleaseIdentityTests(unittest.TestCase):
    def test_current_gui_and_client_gates_match_11(self):
        for name in ('installer/client-setup.ps1', 'scripts/install-client.ps1', 'scripts/launch-client.ps1'):
            self.assertIn(GAME_HASH, (ROOT / name).read_text().lower(), name)
        gui = (ROOT / 'installer/client-setup.ps1').read_text()
        self.assertIn('1.1 build 27483193', gui)
        self.assertIn('v0.2.0-client-preview.1', gui)
        transaction = (ROOT / 'scripts/client-transaction.ps1').read_text()
        self.assertIn('"27483193"', transaction)
        self.assertNotIn('"27085255"', transaction)
        self.assertIn('https://moonsweepers.nocreepers.net/v1/server', transaction)

    def test_package_and_ci_pin_same_adapter(self):
        module = runpy.run_path(str(ROOT / 'scripts/build-client-setup.py'))
        self.assertEqual(module['ADAPTER_SHA256'], DLL_HASH)
        self.assertEqual(module['PACKAGE_VERSION'], '0.2.0-client-preview.1')
        self.assertIn(DLL_HASH, (ROOT / 'scripts/build-client-setup-ci.sh').read_text())
        self.assertIn('version="0.2.0.1"', (ROOT / 'installer/bootstrap.manifest').read_text())


if __name__ == '__main__':
    unittest.main()
