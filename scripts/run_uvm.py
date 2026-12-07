#!/usr/bin/env python3
"""Build and run an RTL assignment with the official UVM library and Verilator."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys

from bootstrap import ROOT, TOOLS, UVM_VERSION, VERILATOR_VERSION


def run(command, log, env, timeout):
    with log.open("w") as stream:
        stream.write("COMMAND: " + repr(command) + "\n")
        stream.flush()
        result = subprocess.run(command, cwd=ROOT, env=env, stdout=stream,
                                stderr=subprocess.STDOUT, timeout=timeout, check=False)
    return result.returncode


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--test", default="lab_test")
    parser.add_argument("--seed", type=int, default=2026)
    parser.add_argument("--jobs", type=int, default=2)
    parser.add_argument("--sources", nargs="+", required=True)
    args = parser.parse_args()
    if args.jobs < 1 or not 0 <= args.seed <= 0xffffffff:
        parser.error("jobs must be positive; seed must be in 0..4294967295")
    build = ROOT / "build/uvm"
    build.mkdir(parents=True, exist_ok=True)
    (build / "run.log").unlink(missing_ok=True)
    local = TOOLS / "sources" / f"verilator-{VERILATOR_VERSION}"
    executable = os.environ.get("VERILATOR")
    if not executable:
        executable = str(local / "bin/verilator") if (local / "bin/verilator_bin").is_file() else "verilator"
    executable = shutil.which(executable)
    if not executable:
        raise RuntimeError("Не найден Verilator. Сначала выполните make bootstrap")
    env = os.environ.copy()
    env.setdefault("CCACHE_DISABLE", "1")
    if executable == str(local / "bin/verilator"):
        env["VERILATOR_ROOT"] = str(local)
    version = subprocess.check_output([executable, "--version"], env=env, text=True).strip()
    match = re.search(r"Verilator (\d+)\.(\d+)", version)
    if not match or tuple(map(int, match.groups())) < (5, 52):
        raise RuntimeError(f"Нужен Verilator >=5.052, найден {version}. Выполните make bootstrap")
    uvm = Path(os.environ.get("UVM_HOME", TOOLS / "sources" / f"uvm-core-{UVM_VERSION}")).resolve()
    if not (uvm / "src/uvm_pkg.sv").is_file():
        raise RuntimeError("Не найдена библиотека UVM. Выполните make bootstrap")
    sources = [(ROOT / name).resolve() for name in args.sources]
    if any(not path.is_file() for path in sources):
        raise RuntimeError("Один из UVM_FILES отсутствует; проверьте список исходников")
    flags = ["--binary", "--timing", "--trace", "--coverage-user", "-Wno-fatal",
             "--top-module", "uvm_tb", "-j", str(args.jobs), "-CFLAGS", "-O0",
             "+define+UVM_NO_DPI", f"+incdir+{uvm / 'src'}", f"+incdir+{ROOT}"]
    digest = hashlib.sha256(repr((executable, version, flags, list(map(str, sources)))).encode())
    dependencies = set(sources) | set((uvm / "src").rglob("*.sv*"))
    for path in ROOT.rglob("*.sv*"):
        if not any(part in (".tools", "build", "__pycache__") for part in path.relative_to(ROOT).parts):
            dependencies.add(path)
    for path in sorted(dependencies):
        digest.update(str(path).encode())
        digest.update(path.read_bytes())
    fingerprint = digest.hexdigest()
    stamp = build / "fingerprint.txt"
    binary = build / "obj/Vuvm_tb"
    if not (binary.is_file() and stamp.is_file() and stamp.read_text() == fingerprint):
        stamp.unlink(missing_ok=True)
        print("Компиляция DUT и UVM; первый запуск может занять несколько минут.", flush=True)
        command = [executable, *flags, "--Mdir", str(build / "obj"), str(uvm / "src/uvm_pkg.sv"),
                   *map(str, sources)]
        if run(command, build / "compile.log", env, 1200):
            raise RuntimeError(f"Ошибка компиляции: {build / 'compile.log'}")
        stamp.write_text(fingerprint)
    (build / "metadata.json").write_text(json.dumps({
        "simulator": version, "uvm": str(uvm), "uvm_dpi": False,
        "test": args.test, "seed": args.seed, "model_sha256": fingerprint,
    }, indent=2) + "\n")
    command = [str(binary), f"+UVM_TESTNAME={args.test}", "+UVM_MAX_QUIT_COUNT=0", "+UVM",
               f"+verilator+seed+{args.seed}", f"+SEED={args.seed}",
               f"+verilator+coverage+file+{build / 'coverage.dat'}"]
    rc = run(command, build / "run.log", env, 60)
    output = (build / "run.log").read_text(errors="replace")
    print(output, end="")
    if rc or f"[RNTST] Running test {args.test}" not in output:
        raise RuntimeError(f"UVM не завершился штатно (exit={rc}); см. build/uvm/run.log")
    counts = [re.search(rf"^UVM_{severity}\s*:\s*(\d+)\s*$", output, re.MULTILINE)
              for severity in ("ERROR", "FATAL")]
    if not all(counts):
        raise RuntimeError("В логе отсутствует UVM Report Summary")
    return int(any(int(match[1]) != 0 for match in counts))


if __name__ == "__main__":
    try:
        sys.exit(main())
    except (RuntimeError, OSError, subprocess.SubprocessError) as exc:
        print(f"UVM_RUN_ERROR: {exc}", file=sys.stderr)
        sys.exit(2)
