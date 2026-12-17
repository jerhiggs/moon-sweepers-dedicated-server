#!/usr/bin/env python3
"""Build the unsigned, fixed-payload Windows client setup (standard library only)."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import stat
import subprocess
import tempfile

PAYLOAD_NAMES = (
    "scripts/install-client.ps1", "scripts/launch-client.ps1",
    "scripts/client-transaction.ps1", "installer/client-setup.ps1",
    "native/out/version.dll", "THIRD_PARTY_NOTICES.md",
    "LICENSES/MinHook-LICENSE.txt", "CLIENT-SETUP.md",
)
ADAPTER_SHA256 = "37cc1e38164c87cb645f5e1b8689ff9dc27aafb0f207e95419079923f6f6c61c"
PACKAGE_VERSION = "0.2.0-client-preview.1"


def read_regular(path):
    """Open each ancestor without following symlinks (Linux MinGW builder)."""
    path = Path(path).absolute()
    if ".." in path.parts:
        raise ValueError("Parent traversal is not a build path")
    directory = os.open(path.anchor, os.O_RDONLY | os.O_DIRECTORY)
    try:
        for component in path.parts[1:-1]:
            child = os.open(component, os.O_RDONLY | os.O_DIRECTORY | os.O_NOFOLLOW,
                            dir_fd=directory)
            os.close(directory)
            directory = child
        fd = os.open(path.name, os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK,
                     dir_fd=directory)
        with os.fdopen(fd, "rb") as source:
            info = os.fstat(source.fileno())
            if not stat.S_ISREG(info.st_mode):
                raise ValueError(f"Not a regular required file: {path}")
            if info.st_size == 0:
                raise ValueError(f"Empty required file: {path}")
            if info.st_size > 64 * 1024 * 1024:
                raise ValueError(f"Required file exceeds 64 MiB safety limit: {path}")
            data = source.read(64 * 1024 * 1024 + 1)
            if len(data) != info.st_size:
                raise ValueError(f"Required file changed while reading: {path}")
            return data
    except OSError as error:
        raise ValueError(f"Missing required regular file or symlink in path: {path}: {error}") from error
    finally:
        os.close(directory)


def collect_payload(root):
    """Snapshot only the compiled-in allowlist; never walk the input tree."""
    result = []
    for resource_id, name in enumerate(PAYLOAD_NAMES, 101):
        data = read_regular(Path(root) / name)
        digest = hashlib.sha256(data).hexdigest()
        if name == "native/out/version.dll" and digest != ADAPTER_SHA256:
            raise ValueError("Pinned adapter SHA256 mismatch; rebuild/override is not permitted")
        result.append({"name": name, "id": resource_id, "data": data,
                       "sha256": digest})
    return result


def ensure_directory(path, mode=0o755):
    """Create/open a directory chain without following any symlink."""
    path = Path(path).absolute()
    if ".." in path.parts:
        raise ValueError("Parent traversal is not a build path")
    fd = os.open(path.anchor, os.O_RDONLY | os.O_DIRECTORY)
    try:
        for component in path.parts[1:]:
            try:
                os.mkdir(component, mode, dir_fd=fd)
            except FileExistsError:
                pass
            child = os.open(component, os.O_RDONLY | os.O_DIRECTORY | os.O_NOFOLLOW, dir_fd=fd)
            os.close(fd)
            fd = child
        return fd
    except OSError as error:
        os.close(fd)
        raise ValueError(f"Invalid output directory or symlink: {path}: {error}") from error


def check_destination(directory_fd, name):
    """Reject unsafe existing outputs before publishing any member of the set."""
    try:
        info = os.stat(name, dir_fd=directory_fd, follow_symlinks=False)
    except FileNotFoundError:
        pass
    else:
        if not stat.S_ISREG(info.st_mode):
            raise ValueError(f"Refusing nonregular output or symlink: {name}")


def publish_file(source, directory_fd, name):
    """Replace only a regular, non-symlink destination, anchored to the open directory."""
    check_destination(directory_fd, name)
    os.replace(source, name, dst_dir_fd=directory_fd)


def build(root=None):
    """Compile a fixed snapshot; root argument is for isolated packaging tests only.

    There is deliberately no command-line root, payload, adapter or compiler override.
    CLI calls locate the repository from this file, never the invoking directory.
    """
    root = Path(root).absolute() if root is not None else Path(__file__).absolute().parents[1]
    payload = collect_payload(root)
    sources = {name: read_regular(root / ("installer/" + name))
               for name in ("bootstrap.c", "bootstrap.manifest")}
    compiler = "x86_64-w64-mingw32-gcc-13-win32"
    windres = "x86_64-w64-mingw32-windres"
    versions = {tool: subprocess.check_output([tool, "--version"], text=True).splitlines()[0]
                for tool in (compiler, windres)}
    private = root / ".private/client-setup"
    output = root / "dist"
    private_fd = ensure_directory(private, 0o700)
    output_fd = None
    try:
        os.fchmod(private_fd, 0o700)
        output_fd = ensure_directory(output)
        for name in ("MoonSweepers-Client-Setup.exe", "SHA256SUMS"):
            check_destination(output_fd, name)
        check_destination(private_fd, "payload-manifest.json")
        with tempfile.TemporaryDirectory(prefix="build-", dir=private) as directory:
            stage = Path(directory)
            for name, data in sources.items():
                (stage / name).write_bytes(data)
            header = ["/* Generated from the exact allowlist snapshot; do not edit. */",
                      "static const Payload payloads[] = {"]
            rc = ['LANGUAGE 0, 0', '1 24 "bootstrap.manifest"']
            for item in payload:
                filename = f"payload-{item['id']}.bin"
                (stage / filename).write_bytes(item["data"])
                rc.append(f"{item['id']} 10 \"{filename}\"")
                name_literal = json.dumps(item["name"].replace("/", "\\"))
                digest = ",".join(f"0x{byte:02x}" for byte in bytes.fromhex(item["sha256"]))
                header.append(f"    {{{item['id']}, L{name_literal}, {len(item['data'])}u, {{{digest}}}}},")
            header.extend(["};", "#define PAYLOAD_COUNT (sizeof(payloads) / sizeof(payloads[0]))", ""])
            (stage / "payload_table.h").write_text("\n".join(header), encoding="ascii")
            (stage / "payload.rc").write_text("\n".join(rc) + "\n", encoding="ascii")
            commands = [
                [windres, "--target=pe-x86-64", "--codepage=65001", "-i", "payload.rc", "-o", "payload.o"],
                [compiler, "-std=c11", "-Os", "-Wall", "-Wextra", "-Werror", "-fno-ident",
                 "-municode", "-mwindows", "-static-libgcc", "-s",
                 "-Wl,--no-insert-timestamp,--nxcompat,--dynamicbase,--high-entropy-va",
                 "bootstrap.c", "payload.o", "-o", "MoonSweepers-Client-Setup.exe",
                 "-lbcrypt", "-ladvapi32", "-lshell32", "-luser32"],
            ]
            for command in commands:
                subprocess.run(command, cwd=stage, check=True)
            executable = stage / "MoonSweepers-Client-Setup.exe"
            digest = hashlib.sha256(executable.read_bytes()).hexdigest()
            evidence = {
                "schema": 1, "authenticode": "unsigned",
                "package_version": PACKAGE_VERSION,
                "status": "experimental prerelease; packaging checks are not Windows or multiplayer acceptance",
                "exe_sha256": digest,
                "payload": [{"name": item["name"], "resource_id": item["id"],
                             "size": len(item["data"]), "sha256": item["sha256"]}
                            for item in payload],
                "source_sha256": {name: hashlib.sha256(data).hexdigest() for name, data in sources.items()},
                "toolchain": versions, "commands": commands,
            }
            (stage / "payload-manifest.json").write_text(json.dumps(evidence, indent=2, sort_keys=True) + "\n", encoding="utf-8")
            (stage / "SHA256SUMS").write_text(digest + "  MoonSweepers-Client-Setup.exe\n", encoding="ascii")
            publish_file(executable, output_fd, executable.name)
            publish_file(stage / "SHA256SUMS", output_fd, "SHA256SUMS")
            publish_file(stage / "payload-manifest.json", private_fd, "payload-manifest.json")
    finally:
        if output_fd is not None:
            os.close(output_fd)
        os.close(private_fd)
    return {"exe": output / "MoonSweepers-Client-Setup.exe", "sums": output / "SHA256SUMS",
            "evidence": private / "payload-manifest.json"}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.parse_args()  # No hidden payload/hash/fixture switches.
    try:
        result = build()
    except (ValueError, OSError, subprocess.CalledProcessError) as error:
        parser.exit(1, f"Client setup build failed: {error}\n")
    print(result["exe"])
    print(result["sums"].read_text(), end="")
    print("Authenticode: unsigned; experimental prerelease, not runtime acceptance.")
    print("Private evidence:", result["evidence"])


if __name__ == "__main__":
    main()
