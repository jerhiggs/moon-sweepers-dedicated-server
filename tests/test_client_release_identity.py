"""Narrow release identity checks; not client runtime or gameplay acceptance."""
from pathlib import Path
import runpy
import unittest

ROOT = Path(__file__).resolve().parents[1]
GAME_HASH = 'f63f970255436884263318acca7ca5b41fa6257bd6a34f8109fd47131f803d00'
DLL_HASH = '8d6c66a43b376061d556fd66309e27c4a9e1d53cb486c2244b06c32ad7c19c59'


class ReleaseIdentityTests(unittest.TestCase):
    def test_current_gui_and_client_gates_match_111(self):
        for name in ('installer/client-setup.ps1', 'scripts/install-client.ps1', 'scripts/launch-client.ps1'):
            self.assertIn(GAME_HASH, (ROOT / name).read_text().lower(), name)
        gui = (ROOT / 'installer/client-setup.ps1').read_text()
        self.assertIn('1.1.1 build 27529147', gui)
        self.assertIn('v0.2.1-client-preview.1', gui)
        transaction = (ROOT / 'scripts/client-transaction.ps1').read_text()
        self.assertIn('"27529147"', transaction)
        self.assertNotIn('"27483193"', transaction)
        self.assertNotIn('"27085255"', transaction)
        self.assertIn('https://moonsweepers.nocreepers.net/v1/server', transaction)

    def test_package_and_ci_pin_same_adapter(self):
        module = runpy.run_path(str(ROOT / 'scripts/build-client-setup.py'))
        self.assertEqual(module['ADAPTER_SHA256'], DLL_HASH)
        self.assertEqual(module['PACKAGE_VERSION'], '0.2.1-client-preview.1')
        self.assertIn(DLL_HASH, (ROOT / 'scripts/build-client-setup-ci.sh').read_text())
        self.assertIn('version="0.2.1.1"', (ROOT / 'installer/bootstrap.manifest').read_text())

    def test_older_explicit_hashes_remain_and_windows_artifact_is_versioned(self):
        for name in ('scripts/install-client.ps1', 'scripts/launch-client.ps1'):
            text = (ROOT / name).read_text().lower()
            for old_hash in ('14f711a6a3b1b7cd803a03f85cc6c6201c5b546ab9b90329533f5cb8ae2e7f13',
                             '106b28aa7deef1054639a5f48c2c3ae9623a309e0e49631d8b5dfa29a6d5b88f',
                             'f76bd4f373cce1a0cbfd9776aec62c4cc3f81db83aa64f4f889023c014744e59',
                             '900ec63617214d282f0c6d932d75953f6b0a06b4390816268a896054ca6077c7'):
                self.assertIn(old_hash, text, name)
        workflow = (ROOT / '.github/workflows/client-setup.yml').read_text()
        self.assertIn('feat/client-1.1.1-27529147', workflow)
        self.assertIn('moon-sweepers-client-0.2.1-preview.1-', workflow)


if __name__ == '__main__':
    unittest.main()
