"""Synthetic importer policy fixtures. Never evidence of runtime compatibility."""
import hashlib
import os
from pathlib import Path
import re
import runpy
import struct
import tempfile
import unittest
from unittest.mock import patch

ROOT=Path(__file__).resolve().parents[1]
M=runpy.run_path(str(ROOT/'container/server/server-import'))
HASH=M['EXPERIMENTAL_SHA256']
ENV={'MOON_EXPERIMENTAL_BUILD':'27085255','MOON_DEDICATED':'1','MOON_CONNECT':''}
class ImportTests(unittest.TestCase):
    def test_candidate_requires_exact_optin(self):
        with patch.dict(os.environ,{},clear=True),self.assertRaises(SystemExit): M['build_info'](HASH)
        with patch.dict(os.environ,ENV,clear=True): self.assertEqual(M['build_info'](HASH),('1.0.7','27085255',False))
    def test_unknown_hash_fails_closed(self):
        with patch.dict(os.environ,ENV,clear=True),self.assertRaises(SystemExit): M['build_info']('0'*64)
    def test_client_and_nonserver_not_optin(self):
        for change in ({'MOON_DEDICATED':'0'},{'MOON_CONNECT':'server'},{'MOON_EXPERIMENTAL_BUILD':'other'}):
            with patch.dict(os.environ,{**ENV,**change},clear=True),self.assertRaises(SystemExit):M['build_info'](HASH)
    def test_existing_allowlists_preserved(self):
        for h,version in M['SUPPORTED_BUILDS'].items():self.assertEqual(M['build_info'](h),(*version,True))
    def test_client_and_native_hash_tables_match(self):
        expected=set(M['SUPPORTED_BUILDS'])|{HASH}
        for name in ('native/build_identity.c','scripts/install-client.ps1','scripts/launch-client.ps1'):
            found=set(x.lower() for x in re.findall(r'[a-fA-F0-9]{64}',(ROOT/name).read_text()))
            self.assertEqual(found,expected,name)
    def test_pe_and_metadata_checked_even_with_known_digest(self):
        with tempfile.TemporaryDirectory() as directory:
            root=Path(directory)
            binary=bytearray(70);binary[:2]=b'MZ';struct.pack_into('<I',binary,60,64);binary[64:68]=b'PE\0\0';struct.pack_into('<H',binary,68,0x8664)
            for name in M['FILES']:(root/name).write_bytes(binary)
            for name in M['DIRECTORIES']:(root/name).mkdir()
            meta=root/'MoonSweepers_Data/il2cpp_data/Metadata/global-metadata.dat';meta.parent.mkdir(parents=True);meta.write_bytes(struct.pack('<II',0xFAB11BAF,108))
            with patch.dict(os.environ,ENV,clear=True):
                with self.assertRaises(SystemExit):M['validate_game'](root) # not a real game hash
                with patch.object(hashlib,'sha256') as digest:
                    digest.return_value.hexdigest.return_value=HASH
                    self.assertEqual(M['validate_game'](root),HASH)
                    meta.write_bytes(struct.pack('<II',0xFAB11BAF,999))
                    with self.assertRaises(SystemExit):M['validate_game'](root)
                    meta.write_bytes(struct.pack('<II',0xFAB11BAF,108))
                    struct.pack_into('<H',binary,68,0x014c);(root/'MoonSweepers.exe').write_bytes(binary)
                    with self.assertRaises(SystemExit):M['validate_game'](root)
if __name__=='__main__':unittest.main()
