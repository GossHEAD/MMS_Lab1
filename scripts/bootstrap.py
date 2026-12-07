#!/usr/bin/env python3
"""Install the pinned open UVM toolchain locally; no sudo or paid tools."""
import argparse
import hashlib
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tarfile
import urllib.request

ROOT = Path(__file__).resolve().parents[1]
TOOLS = ROOT / ".tools"
VERILATOR_VERSION = "5.052"
UVM_VERSION = "2020.3.1"
PACKAGES = (
    ("verilator-v5.052.tar.gz", "verilator-5.052",
     "https://codeload.github.com/verilator/verilator/tar.gz/refs/tags/v5.052",
     "8c8d2e11e6ad32f641dd250742a94195ddecb912e2e2dabe2f42ddbbb99c1092"),
    ("uvm-core-2020.3.1.tar.gz", "uvm-core-2020.3.1",
     "https://codeload.github.com/accellera-official/uvm-core/tar.gz/refs/tags/2020.3.1",
     "f55bdbc02cc500d4a2f41b31bad127653289eb2073f806ce156fb82662b362b8"),
)


def unpack(package, offline):
    name, folder, url, expected = package
    archive = TOOLS / "downloads" / name
    if not archive.exists():
        if offline:
            raise RuntimeError(f"Для offline-установки положите архив {name} в .tools/downloads/")
        print(f"Download {name}", flush=True)
        temporary = archive.with_suffix(".partial")
        try:
            with urllib.request.urlopen(url, timeout=60) as response, temporary.open("wb") as stream:
                shutil.copyfileobj(response, stream)
            temporary.replace(archive)
        except Exception as exc:
            temporary.unlink(missing_ok=True)
            # Do not include proxy URLs or credentials in error messages.
            raise RuntimeError(f"Не удалось скачать {name}: {type(exc).__name__}") from None
    if hashlib.sha256(archive.read_bytes()).hexdigest() != expected:
        raise RuntimeError(f"SHA-256 не совпадает: {archive}. Удалите архив и повторите загрузку.")
    destination = TOOLS / "sources" / folder
    if not destination.exists():
        print(f"Extract {name}", flush=True)
        with tarfile.open(archive, "r:gz") as source:
            members = source.getmembers()
            for member in members:
                path = Path(member.name)
                safe_link = (member.issym() and Path(member.linkname).name == member.linkname and
                             member.linkname not in (".", ".."))
                if (path.is_absolute() or ".." in path.parts or not path.parts or
                        path.parts[0] != folder or not (member.isfile() or member.isdir() or safe_link)):
                    raise RuntimeError(f"Неподдерживаемая запись в архиве {name}")
            source.extractall(TOOLS / "sources", members=members)
    return destination


def command(argv, cwd, log):
    print(f"Build: {argv[0]} (log: {log.relative_to(ROOT)})", flush=True)
    environment = {**os.environ, "CCACHE_DISABLE": "1"}
    environment.pop("VERILATOR_ROOT", None)
    with log.open("w") as stream:
        result = subprocess.run(argv, cwd=cwd, env=environment, stdout=stream,
                                stderr=subprocess.STDOUT, timeout=1800, check=False)
    if result.returncode:
        raise RuntimeError(f"Команда {argv[0]} завершилась с кодом {result.returncode}: {log}")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--offline", action="store_true", help="Use cached, SHA-256 checked archives only")
    parser.add_argument("--jobs", type=int, default=2)
    args = parser.parse_args()
    if args.jobs < 1:
        parser.error("--jobs must be positive")
    for required in ("autoconf", "perl", "g++", "make", "flex", "bison"):
        if not shutil.which(required):
            raise RuntimeError(f"Не найден {required}; пакеты для установки перечислены в docs/huffman/assignment-1.md")
    for directory in ("downloads", "sources", "logs"):
        (TOOLS / directory).mkdir(parents=True, exist_ok=True)
    verilator, uvm = [unpack(package, args.offline) for package in PACKAGES]
    binary = verilator / "bin/verilator_bin"
    if not binary.is_file():
        command(["autoconf"], verilator, TOOLS / "logs/autoconf.log")
        command(["./configure", f"--prefix={verilator / 'install'}"],
                verilator, TOOLS / "logs/configure.log")
        command(["make", "-C", "src", f"-j{args.jobs}", "opt"],
                verilator, TOOLS / "logs/build.log")
    result = subprocess.run([str(verilator / "bin/verilator"), "--version"],
                            text=True, capture_output=True, check=True)
    if f"Verilator {VERILATOR_VERSION} " not in result.stdout:
        raise RuntimeError("Неожиданная версия локального Verilator")
    print(result.stdout.strip())
    print(f"UVM {UVM_VERSION}: {uvm.relative_to(ROOT)}")
    print("Ready: make uvm")
    return 0


if __name__ == "__main__":
    try:
        sys.exit(main())
    except (RuntimeError, OSError, subprocess.SubprocessError) as exc:
        print(f"BOOTSTRAP_ERROR: {exc}", file=sys.stderr)
        sys.exit(2)
