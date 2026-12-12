import importlib.util
import pathlib
import unittest
spec = importlib.util.spec_from_file_location('runtime_checks', pathlib.Path(__file__).resolve().parents[1] / 'container/server/runtime_checks.py')
m = importlib.util.module_from_spec(spec)
spec.loader.exec_module(m)

class FinalSaveTests(unittest.TestCase):
    good = dict(phase='stopped', save_pending=False, save_failed=False, save_completed=1, world_bound=True)
    def test_confirmed_save(self): self.assertTrue(m.final_save_ok(self.good))
    def test_no_world_is_not_a_save(self): self.assertFalse(m.final_save_ok({**self.good, 'world_bound': False}))
    def test_no_completion_is_not_a_save(self): self.assertFalse(m.final_save_ok({**self.good, 'save_completed': 0}))
    def test_failure_is_not_success(self): self.assertFalse(m.final_save_ok({**self.good, 'save_failed': True}))
    def test_missing_fields_rejected(self): self.assertFalse(m.final_save_ok({}))
    def test_pending_rejected(self): self.assertFalse(m.final_save_ok({**self.good, 'save_pending': True}))
    def test_in_game_is_not_stopped(self): self.assertFalse(m.final_save_ok({**self.good, 'phase': 'world-bound'}))
    def test_guard_limit(self):
        self.assertEqual(m.resource_fault(9*1024**3, 1, 1), 'disk reserve')
        self.assertEqual(m.resource_fault(11*1024**3, 65*1024**2, 1), 'log size')
        self.assertIsNone(m.resource_fault(11*1024**3, 1, 1))
if __name__ == '__main__': unittest.main()
