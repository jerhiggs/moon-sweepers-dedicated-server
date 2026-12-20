"""Focused 1.1.1 identity tests; not gameplay/ABI compatibility evidence."""
import os
from pathlib import Path
import runpy
import unittest
from unittest.mock import patch

ROOT = Path(__file__).resolve().parents[1]
M = runpy.run_path(str(ROOT / 'container/server/server-import'))
HASH = 'f63f970255436884263318acca7ca5b41fa6257bd6a34f8109fd47131f803d00'
OLD = '900ec63617214d282f0c6d932d75953f6b0a06b4390816268a896054ca6077c7'
ENV = {'MOON_EXPERIMENTAL_BUILD': '27529147', 'MOON_DEDICATED': '1', 'MOON_CONNECT': ''}

class Moon111ImportTests(unittest.TestCase):
    def test_exact_candidate_is_experimental(self):
        with patch.dict(os.environ, ENV, clear=True):
            self.assertEqual(M['build_info'](HASH), ('1.1.1', '27529147', False))

    def test_missing_wrong_or_client_optin_rejected(self):
        for env in ({}, {**ENV, 'MOON_EXPERIMENTAL_BUILD': '27483193'},
                    {**ENV, 'MOON_DEDICATED': '0'}, {**ENV, 'MOON_CONNECT': 'server'}):
            with self.subTest(env=env), patch.dict(os.environ, env, clear=True):
                with self.assertRaises(SystemExit):
                    M['build_info'](HASH)

    def test_old_exact_gate_preserved(self):
        with patch.dict(os.environ, {**ENV, 'MOON_EXPERIMENTAL_BUILD': '27483193'}, clear=True):
            self.assertEqual(M['build_info'](OLD), ('1.1', '27483193', False))
        with patch.dict(os.environ, ENV, clear=True):
            with self.assertRaises(SystemExit):
                M['build_info'](OLD)
            with self.assertRaises(SystemExit):
                M['build_info']('f63f970255436884263318acca7ca5b41fa6257bd6a34f8109fd47131f803d01')

    def test_supported_table_unchanged(self):
        self.assertEqual(M['SUPPORTED_BUILDS'], {
            '14f711a6a3b1b7cd803a03f85cc6c6201c5b546ab9b90329533f5cb8ae2e7f13': ('1.0.5', '26317497'),
            '106b28aa7deef1054639a5f48c2c3ae9623a309e0e49631d8b5dfa29a6d5b88f': ('1.0.6', '26682829'),
        })

if __name__ == '__main__':
    unittest.main(verbosity=2)
