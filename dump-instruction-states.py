#!/usr/bin/env python3

import argparse
from pathlib import Path
import subprocess
import sys


ROOT = Path(__file__).resolve().parent
CASES = [
    ("BEGIN", "BEGIN", "test001"),
    ("CONST", "CONST", "test001"),
    ("STRING", "STRING", "test034"),
    ("SEXP", "SEXP", "test040"),
    ("STA", "STA", "test034"),
    ("ELEM", "ELEM", "test034"),
    ("JMP", "JMP", "test009"),
    ("CJMP_z", 'CJMP ("z", 12)', "test011"),
    ("CJMP_nz", 'CJMP ("nz", 13)', "test009"),
    ("END", "END", "test001"),
    ("CLOSURE", "CLOSURE", "test059"),
    ("CALLC", "CALLC", "test059"),
    ("CALL", "CALL", "test024"),
    ("CALL_TAIL", "CALL_TAIL", "test059"),
    ("CALLC_TAIL", "CALLC_TAIL", "test097"),
    ("RET", "RET", None),
    ("DROP", "DROP", "test001"),
    ("DUP", "DUP", "test040"),
    ("SWAP", "SWAP", None),
    ("TAG", "TAG", "test040"),
    ("ARRAY", "ARRAY", "test082"),
    ("FAIL", "FAIL", None),
    ("LINE", "LINE", "test001"),
]
CASES += [
    (f"{operation}_{designation.lower()}",
     f"{operation} ({designation} ({value}))", fixture)
    for operation, designation, value, fixture in [
        ("LD", "Access", "0", "test093"),
        ("LD", "Arg", "0", "test024"),
        ("LD", "Global", '"global_0"', "test001"),
        ("LD", "Local", "0", "test009"),
        ("ST", "Access", "1", "test099"),
        ("ST", "Arg", "1", "test082"),
        ("ST", "Global", '"global_0"', "test001"),
        ("ST", "Local", "0", "test009"),
    ]
]
UNAVAILABLE_REASONS = {
    "FAIL": "test041 contains FAIL, but executing it raises an SM error, so no after-state exists",
}
CASES += [
    (f"BINOP_{name}", f'BINOP ("{operator}")', fixture)
    for name, operator, fixture in [
        ("add", "+", "test002"), ("subtract", "-", "test003"),
        ("multiply", "*", "test001"), ("divide", "/", "test003"),
        ("modulo", "%", "test003"), ("less", "<", "test006"),
        ("less_equal", "<=", "test006"), ("greater", ">", "test006"),
        ("greater_equal", ">=", "test006"), ("equal", "==", "test006"),
        ("not_equal", "!=", "test006"), ("and", "&&", "test015"),
        ("not", "!!", None),
    ]
]
CASES += [
    (f"BUILTIN_{name}", f'BUILTIN ("{name}", {count})', fixture)
    for name, count, fixture in [
        ("read", 0, "test001"), ("write", 1, "test001"),
        ("length", 1, "test034"), ("string", 1, "test045"),
        (".array", 2, "test036"),
    ]
]
CASES += [
    (f"BUILTIN_TAIL_{name}", f'BUILTIN_TAIL ("{name}", {count})', fixture)
    for name, count, fixture in [
        ("read", 0, None), ("write", 1, "test025"),
        ("length", 1, None),
    ]
]
CASES += [
    (f"PATT_{name}", f"PATT ({name})", fixture)
    for name, fixture in [
        ("StrCmp", "test082"), ("String", "test082"),
        ("Array", None), ("Sexp", None), ("Boxed", None),
        ("UnBoxed", "test082"), ("Closure", "test063"),
    ]
]


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--out-dir", type=Path, default=ROOT / "instruction-states")
    parser.add_argument("--limit", type=int, help="Run only the first N cases")
    parser.add_argument("--timeout", type=int, default=120,
                        help="Maximum seconds for each before/after run (default: 120)")
    args = parser.parse_args()
    if args.limit is not None and args.limit < 1:
        parser.error("--limit must be positive")
    if args.timeout < 1:
        parser.error("--timeout must be positive")
    selected = CASES[:args.limit]
    args.out_dir.mkdir(parents=True, exist_ok=True)
    build = subprocess.run(["make", "-C", str(ROOT / "ocaml"), "RunPaired"])
    if build.returncode:
        return build.returncode
    failures = 0
    for name, instruction, fixture in selected:
        output = args.out_dir / f"{name}.txt"
        output.write_bytes(b"")
        if fixture is None:
            reason = UNAVAILABLE_REASONS.get(name, "no matching .bc fixture")
            print(f"UNAVAILABLE {name}: {reason}", file=sys.stderr)
            failures += 1
            continue
        prefix = ROOT / "lama-artifacts" / fixture
        paths = [Path(f"{prefix}.{suffix}") for suffix in ("bc", "s", "input")]
        if any(not path.is_file() for path in paths):
            print(f"MISSING {name}: {fixture} fixture is incomplete", file=sys.stderr)
            failures += 1
            continue
        for phase in ("--before", "--after"):
            command = [str(ROOT / "ocaml" / "RunPaired"),
                       *(str(path) for path in paths),
                       "--instruction", instruction, phase, "--out", str(output)]
            try:
                result = subprocess.run(command, capture_output=True, text=True,
                                        timeout=args.timeout)
            except subprocess.TimeoutExpired:
                print(f"TIMEOUT {name} {phase}: exceeded {args.timeout}s",
                      file=sys.stderr)
                failures += 1
                continue
            if result.returncode:
                print(f"FAIL {name} {phase}: {result.stderr.strip()}", file=sys.stderr)
                failures += 1
            else:
                print(f"PASS {name} {phase}: {output}")
    return 1 if failures else 0


if __name__ == "__main__":
    raise SystemExit(main())
