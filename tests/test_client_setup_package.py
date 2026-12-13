"""Client-setup packaging tests: synthetic fixtures, never multiplayer proof."""
import hashlib
import json
import os
from pathlib import Path
import runpy
import struct
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]
ALLOWLIST = (
    "scripts/install-client.ps1", "scripts/launch-client.ps1",
    "scripts/client-transaction.ps1", "installer/client-setup.ps1",
    "native/out/version.dll", "THIRD_PARTY_NOTICES.md",
    "LICENSES/MinHook-LICENSE.txt", "CLIENT-SETUP.md",
)
ADAPTER_SHA256 = "faf712666c95ba33695a41e2bd94d6f02e47473866bf8073f5b68794f7ff563b"


def pe_info(data):
    """Independent small PE32+ reader; inspect exact resource bytes, not strings."""
    pe = struct.unpack_from("<I", data, 0x3c)[0]
    if data[:2] != b"MZ" or data[pe:pe + 4] != b"PE\0\0":
        raise AssertionError("Not a PE")
    machine, sections, timestamp = struct.unpack_from("<HHI", data, pe + 4)
    optional = pe + 24
    size_optional = struct.unpack_from("<H", data, pe + 20)[0]
    if struct.unpack_from("<H", data, optional)[0] != 0x20b:
        raise AssertionError("Not PE32+")
    section_data = []
    for index in range(sections):
        offset = optional + size_optional + index * 40
        vsize, rva, rawsize, raw = struct.unpack_from("<IIII", data, offset + 8)
        section_data.append((rva, max(vsize, rawsize), raw))

    def file_offset(rva):
        for base, size, raw in section_data:
            if base <= rva < base + size:
                return raw + rva - base
        raise AssertionError("RVA outside sections")

    resource_rva, _ = struct.unpack_from("<II", data, optional + 112 + 2 * 8)
    resource_base = file_offset(resource_rva)
    resources = {}

    def walk(relative, names=()):
        offset = resource_base + relative
        named, numbered = struct.unpack_from("<HH", data, offset + 12)
        if named:
            raise AssertionError("Unexpected named resource")
        for index in range(numbered):
            name, child = struct.unpack_from("<II", data, offset + 16 + 8 * index)
            if child & 0x80000000:
                walk(child & 0x7fffffff, names + (name,))
            else:
                rva, size = struct.unpack_from("<II", data, resource_base + child)
                start = file_offset(rva)
                resources[names + (name,)] = data[start:start + size]

    walk(0)
    return {
        "machine": machine, "timestamp": timestamp,
        "subsystem": struct.unpack_from("<H", data, optional + 68)[0],
        "dll_characteristics": struct.unpack_from("<H", data, optional + 70)[0],
        "certificate": struct.unpack_from("<II", data, optional + 112 + 4 * 8),
        "resources": resources,
    }


class PackageTests(unittest.TestCase):
    def setUp(self):
        private = ROOT / ".private"
        private.mkdir(exist_ok=True)
        self.temp = tempfile.TemporaryDirectory(prefix="setup-test-", dir=private)
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name) / "fixture root ü"
        self.root.mkdir()
        for name in ALLOWLIST:
            path = self.root / name
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_bytes((ROOT / name).read_bytes() if name.endswith("version.dll")
                             else ("Synthetic test fixture: " + name + "\n").encode())

    def module(self):
        script = ROOT / "scripts/build-client-setup.py"
        self.assertTrue(script.is_file(), "missing client setup packaging implementation")
        return runpy.run_path(str(script))

    def test_exact_payload_snapshot_excludes_unlisted_files(self):
        (self.root / "game-secret.dat").write_bytes(b"must not be packaged")
        (self.root / "scripts/extra.ps1").write_bytes(b"must not be packaged")
        payload = self.module()["collect_payload"](self.root)
        self.assertEqual(tuple(item["name"] for item in payload), ALLOWLIST)
        self.assertEqual(len(set(item["id"] for item in payload)), len(ALLOWLIST))
        for item in payload:
            self.assertEqual(item["data"], (self.root / item["name"]).read_bytes())
            self.assertEqual(item["sha256"], hashlib.sha256(item["data"]).hexdigest())
        self.assertEqual(payload[4]["sha256"], ADAPTER_SHA256)

    def test_missing_payload_fails_closed(self):
        collect = self.module()["collect_payload"]
        for name in ALLOWLIST:
            with self.subTest(name=name):
                path = self.root / name
                data = path.read_bytes()
                path.unlink()
                with self.assertRaisesRegex(ValueError, "Missing|required|regular"):
                    collect(self.root)
                path.write_bytes(data)

    def test_changed_adapter_fails_closed_without_override(self):
        (self.root / "native/out/version.dll").write_bytes(b"not the pinned adapter")
        with self.assertRaisesRegex(ValueError, "adapter.*SHA256"):
            self.module()["collect_payload"](self.root)

    def test_payload_symlink_file_parent_and_root_are_rejected(self):
        collect = self.module()["collect_payload"]
        path = self.root / "CLIENT-SETUP.md"
        original = self.root / "real-doc.md"
        path.rename(original)
        path.symlink_to(original)
        with self.assertRaisesRegex(ValueError, "[Ss]ymlink"):
            collect(self.root)
        path.unlink()
        original.rename(path)
        scripts = self.root / "scripts"
        original = self.root / "real-scripts"
        scripts.rename(original)
        scripts.symlink_to(original, target_is_directory=True)
        with self.assertRaisesRegex(ValueError, "[Ss]ymlink"):
            collect(self.root)
        scripts.unlink()
        original.rename(scripts)
        alias = self.root.parent / "alias"
        alias.symlink_to(self.root, target_is_directory=True)
        with self.assertRaisesRegex(ValueError, "[Ss]ymlink"):
            collect(alias)

    def test_empty_or_nonregular_payload_is_rejected(self):
        path = self.root / "CLIENT-SETUP.md"
        path.write_bytes(b"")
        with self.assertRaisesRegex(ValueError, "[Ee]mpty"):
            self.module()["collect_payload"](self.root)
        path.unlink()
        path.mkdir()
        with self.assertRaisesRegex(ValueError, "regular"):
            self.module()["collect_payload"](self.root)

    def prepare_bootstrap(self):
        for name in ("installer/bootstrap.c", "installer/bootstrap.manifest"):
            self.assertTrue((ROOT / name).is_file(), "missing native bootstrap: " + name)
            (self.root / name).write_bytes((ROOT / name).read_bytes())

    def test_real_compile_has_only_exact_resources_and_is_deterministic(self):
        self.prepare_bootstrap()
        build = self.module().get("build")
        self.assertTrue(callable(build), "missing native build pipeline")
        result = build(self.root)
        first = result["exe"].read_bytes()
        info = pe_info(first)
        self.assertEqual(info["machine"], 0x8664)
        self.assertEqual(info["subsystem"], 2)
        self.assertEqual(info["timestamp"], 0)
        self.assertEqual(info["certificate"], (0, 0), "must honestly remain unsigned")
        self.assertEqual(info["dll_characteristics"] & 0x160, 0x160)
        self.assertEqual(set(info["resources"]),
                         {(10, index, 0) for index in range(101, 109)} | {(24, 1, 0)})
        for index, name in enumerate(ALLOWLIST, 101):
            self.assertEqual(info["resources"][(10, index, 0)],
                             (self.root / name).read_bytes(), name)
        manifest = info["resources"][(24, 1, 0)]
        self.assertIn(b'level="asInvoker"', manifest)
        self.assertIn(b'uiAccess="false"', manifest)
        self.assertNotIn(b"requireAdministrator", manifest)
        digest = hashlib.sha256(first).hexdigest()
        self.assertEqual(result["sums"].read_text(), digest + "  MoonSweepers-FixedServer-Setup.exe\n")
        evidence = json.loads(result["evidence"].read_text())
        self.assertEqual(evidence["exe_sha256"], digest)
        self.assertEqual(evidence["authenticode"], "unsigned")
        self.assertEqual(tuple(entry["name"] for entry in evidence["payload"]), ALLOWLIST)
        self.assertNotEqual(result["evidence"].parent, result["exe"].parent)
        for entry in evidence["payload"]:
            self.assertEqual(entry["sha256"], hashlib.sha256((self.root / entry["name"]).read_bytes()).hexdigest())
        second = build(self.root)["exe"].read_bytes()
        self.assertEqual(first, second, "different random build directories must not affect bytes")
        imports = subprocess.check_output(["x86_64-w64-mingw32-objdump", "-p", str(result["exe"])], text=True)
        libraries = {line.split(":", 1)[1].strip().lower() for line in imports.splitlines() if "DLL Name:" in line}
        self.assertTrue(libraries <= {"kernel32.dll", "msvcrt.dll", "bcrypt.dll", "advapi32.dll", "user32.dll", "shell32.dll"}, libraries)
        self.assertIn("bcrypt.dll", libraries)

    def test_native_safety_contract_is_explicit(self):
        source_path = ROOT / "installer/bootstrap.c"
        self.assertTrue(source_path.is_file(), "missing native security boundary")
        source = source_path.read_text()
        for token in (
            "BCryptOpenAlgorithmProvider", "BCRYPT_SHA256_ALGORITHM", "BCryptGenRandom",
            "CREATE_NEW", "FILE_FLAG_OPEN_REPARSE_POINT", "FILE_ATTRIBUTE_REPARSE_POINT",
            "ConvertStringSecurityDescriptorToSecurityDescriptorW", "D:P", "TokenUser",
            "GetSecurityInfo", "GetSecurityDescriptorControl", "SE_DACL_PROTECTED", "EqualSid",
            "GetSystemDirectoryW", "CreateProcessW", "WaitForSingleObject",
            "GetExitCodeProcess", "MessageBoxW", "--verify-only", "--extract-to",
            "-NoLogo -NoProfile -NonInteractive -STA -ExecutionPolicy Bypass -File",
        ):
            self.assertTrue(token in source, "Missing native safety primitive: " + token)
        for forbidden in ("ShellExecute", "system(", "_wsystem(", "RemoveDirectoryTree", "FindFirstFile", "runas", "-EncodedCommand"):
            self.assertNotIn(forbidden, source)
        entry = source[source.index("int WINAPI wWinMain"):]
        self.assertLess(entry.index("verify_resources("), entry.index("create_workspace("))
        self.assertLess(entry.index("extract_payload("), entry.index("launch_gui("))

    def test_unsafe_output_is_rejected_before_replacing_any_artifact(self):
        self.prepare_bootstrap()
        output = self.root / "dist"
        output.mkdir()
        exe = output / "MoonSweepers-FixedServer-Setup.exe"
        exe.write_bytes(b"previous known build")
        outside = self.root / "do-not-touch.txt"
        outside.write_bytes(b"private sentinel")
        (output / "SHA256SUMS").symlink_to(outside)
        with self.assertRaisesRegex(ValueError, "symlink"):
            self.module()["build"](self.root)
        self.assertEqual(outside.read_bytes(), b"private sentinel")
        self.assertEqual(exe.read_bytes(), b"previous known build")

    def test_build_missing_input_leaves_no_outputs(self):
        (self.root / "CLIENT-SETUP.md").unlink()
        with self.assertRaisesRegex(ValueError, "required"):
            self.module()["build"](self.root)
        self.assertFalse((self.root / "dist").exists())
        self.assertFalse((self.root / ".private").exists())

    def test_bootstrap_sources_cannot_be_symlinks(self):
        self.prepare_bootstrap()
        for name in ("bootstrap.c", "bootstrap.manifest"):
            with self.subTest(name=name):
                path = self.root / "installer" / name
                original = path.with_suffix(path.suffix + ".original")
                path.rename(original)
                path.symlink_to(original)
                try:
                    with self.assertRaisesRegex(ValueError, "symlink"):
                        self.module()["build"](self.root)
                    self.assertFalse((self.root / "dist").exists())
                finally:
                    path.unlink()
                    original.rename(path)

    def test_output_directories_cannot_be_symlinks(self):
        self.prepare_bootstrap()
        outside = self.root / "outside"
        outside.mkdir()
        for name in ("dist", ".private"):
            with self.subTest(name=name):
                path = self.root / name
                if path.exists():
                    # The prior subcase may have created an empty private evidence directory.
                    (path / "client-setup").rmdir()
                    path.rmdir()
                path.symlink_to(outside, target_is_directory=True)
                try:
                    with self.assertRaisesRegex(ValueError, "symlink"):
                        self.module()["build"](self.root)
                    self.assertEqual(list(outside.iterdir()), [])
                finally:
                    path.unlink()

    def test_special_oversize_and_traversing_inputs_are_rejected(self):
        read = self.module()["read_regular"]
        fifo = self.root / "pipe"
        os.mkfifo(fifo)
        with self.assertRaisesRegex(ValueError, "regular"):
            read(fifo)
        oversized = self.root / "oversized"
        with oversized.open("wb") as stream:
            stream.truncate(64 * 1024 * 1024 + 1)
        with self.assertRaisesRegex(ValueError, "safety limit"):
            read(oversized)
        with self.assertRaisesRegex(ValueError, "traversal"):
            read(self.root / "scripts/../CLIENT-SETUP.md")

    def test_cli_rejects_payload_and_compiler_overrides(self):
        script = ROOT / "scripts/build-client-setup.py"
        for args in (["--root", str(self.root)], ["--adapter-sha256", "0" * 64],
                     ["--fixture"], ["--compiler", "true"], ["--payload", "extra"]):
            with self.subTest(args=args):
                completed = subprocess.run(["python3", str(script), *args], cwd=self.root,
                                           capture_output=True, text=True)
                self.assertNotEqual(completed.returncode, 0)
                self.assertIn("unrecognized arguments", completed.stderr)
        self.assertFalse((self.root / "dist").exists())

    def test_cli_detects_repository_from_its_file_not_cwd(self):
        self.prepare_bootstrap()
        script = self.root / "scripts/build-client-setup.py"
        script.write_bytes((ROOT / "scripts/build-client-setup.py").read_bytes())
        completed = subprocess.run(["python3", str(script)], cwd=self.root.parent,
                                   capture_output=True, text=True)
        self.assertEqual(completed.returncode, 0, completed.stderr)
        self.assertIn("Authenticode: unsigned", completed.stdout)
        self.assertTrue((self.root / "dist/MoonSweepers-FixedServer-Setup.exe").is_file())
        self.assertFalse((self.root.parent / "dist").exists())


if __name__ == "__main__":
    unittest.main()
