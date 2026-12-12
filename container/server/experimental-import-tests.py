import io,os,runpy,struct,unittest
from pathlib import Path
from unittest.mock import patch
m=runpy.run_path(str(Path(__file__).with_name('server-import')))
root=Path(os.environ.get('MOON_TEST_GAME','/import/game'))
sha='f76bd4f373cce1a0cbfd9776aec62c4cc3f81db83aa64f4f889023c014744e59'
optin={'MOON_EXPERIMENTAL_BUILD':'27085255','MOON_DEDICATED':'1','MOON_CONNECT':''}
class ExperimentalImportTests(unittest.TestCase):
    def test_default_rejects_current_game(self):
        with patch.dict(os.environ,{},clear=True),self.assertRaises(SystemExit):m['validate_game'](root)
    def test_exact_optin_accepts_actual_copied_game(self):
        with patch.dict(os.environ,optin,clear=True):self.assertEqual(m['validate_game'](root),sha)
    def test_nonserver_rejected(self):
        with patch.dict(os.environ,{**optin,'MOON_DEDICATED':'0'},clear=True),self.assertRaises(SystemExit):m['validate_game'](root)
    def test_client_mode_rejected(self):
        with patch.dict(os.environ,{**optin,'MOON_CONNECT':'example'},clear=True),self.assertRaises(SystemExit):m['validate_game'](root)
    def test_other_build_rejected(self):
        with patch.dict(os.environ,{**optin,'MOON_EXPERIMENTAL_BUILD':'26682829'},clear=True),self.assertRaises(SystemExit):m['validate_game'](root)
    def test_hash_gate_not_universal(self):
        with patch.dict(os.environ,optin,clear=True),self.assertRaises(SystemExit):m['build_info']('0'*64)
    def test_honest_classification(self):
        with patch.dict(os.environ,optin,clear=True):
            self.assertEqual(m['build_info'](sha),('1.0.7','27085255',False))
            self.assertNotIn(sha,m['SUPPORTED_BUILDS'])
            for digest,info in m['SUPPORTED_BUILDS'].items():self.assertEqual(m['build_info'](digest),(*info,True))
    def test_metadata_gate_still_enforced(self):
        original_open=Path.open
        def open_file(path,*args,**kwargs):
            if path.name=='global-metadata.dat':return io.BytesIO(struct.pack('<II',0xFAB11BAF,999))
            return original_open(path,*args,**kwargs)
        with patch.dict(os.environ,optin,clear=True),patch.object(Path,'open',open_file),self.assertRaises(SystemExit):m['validate_game'](root)
unittest.main(verbosity=2)
