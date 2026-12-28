#!/usr/bin/env python3
"""Finds what is easily forgotten in a change: documentation, settings, traces, links. Takes seconds and needs only Python.

    python3 tools/gate.py               against origin/main (or main)
    python3 tools/gate.py v0.0.2        against a release

It exits with 1 if something is missing.
"""
import pathlib
import re
import shutil
import subprocess
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
problems, notes = [], []


def git(*args):
    run = subprocess.run(["git", "-C", str(ROOT), *args], capture_output=True, text=True)
    return run.stdout if run.returncode == 0 else None


def read(path):
    return (ROOT / path).read_text(encoding="utf-8")


LUA = {p.name: p for p in sorted([*ROOT.glob("*.lua"), *(ROOT / "src").rglob("*.lua")])}
code = {name: path.read_text(encoding="utf-8") for name, path in LUA.items()}
base = next((b for b in (sys.argv[1:] or ["origin/main", "main"]) if git("rev-parse", "--verify", "-q", b + "^{commit}")), None)
if sys.argv[1:] and not base:
    sys.exit(f"gate: there is no {sys.argv[1]} in this repository")
if not base:
    notes.append("no git history here: nothing compared with an older version")
at_base = lambda path: git("show", f"{base}:{path}") if base else None

# ---- papers ---------------------------------------------------------------
dev = read("docs/DEVELOPMENT.md")
for name, path in LUA.items():
    folder = path.parent.relative_to(ROOT)
    if path.parent == ROOT:
        if name not in ("main.lua", "_meta.lua"):
            problems.append(f"{name} belongs in a folder of src/, not next to main.lua")
    elif not (path.parent / "README.md").exists() or f"`{name}`" not in read(folder / "README.md"):
        problems.append(f"{folder / name} isn't in the table of {folder}/README.md")
runners = read("tests/run.sh") + read("tools/test.sh")
for test in sorted(p.stem for p in (ROOT / "tests").glob("*.lua")):
    if test != "driver":
        if not re.search(rf"\b{test}\b", runners):
            problems.append(f"tests/{test}.lua is run by neither tests/run.sh nor tools/test.sh")
        if f"`{test}`" not in dev:
            problems.append(f"tests/{test}.lua isn't in the table of tests in docs/DEVELOPMENT.md")
for page in ROOT.rglob("*.md"):
    if {"dist", ".git", ".claude", "node_modules"} & set(page.relative_to(ROOT).parts):
        continue
    for link in re.findall(r"\]\((?!https?:|mailto:|#)([^)#\s]+)", page.read_text(encoding="utf-8")):
        if not (page.parent / link).exists():
            problems.append(f"{page.relative_to(ROOT)}: broken link to {link}")

# ---- readable code ---------------------------------------------------------------
marked = {(name, title.strip()) for name, text in code.items() for title in re.findall(r"^-- CORE: (.+)$", text, re.M)}
listed = set(re.findall(r"^\| \[`([\w.]+)`\]\([^)]*\) \| ([^|]+?) \|", dev.split("### Where the logic is")[1].split("\n## ")[0], re.M))
for name, title in sorted(marked - listed):
    problems.append(f'"CORE: {title}" in {name} isn\'t in the table "Where the logic is" in docs/DEVELOPMENT.md')
for name, title in sorted(listed - marked):
    problems.append(f'docs/DEVELOPMENT.md says {name} has "CORE: {title}", but it hasn\'t')
style = subprocess.run([sys.executable, str(ROOT / "tools/style.py")], capture_output=True, text=True)
if style.returncode:
    problems.append("the code doesn't explain itself everywhere: run python3 tools/style.py")

# ---- the reader's data -------------------------------------------------------
KEY = re.compile(r'Kit\.(?:set|get)\(\s*"([a-z_]+)"')
keys = {key for text in code.values() for key in KEY.findall(text)}
known = set(re.findall(r"^    ([a-z_]+) = ", code["comfort_export.lua"], re.M))
for key in sorted({k for text in code.values() for k in re.findall(r'Kit\.set\(\s*"([a-z_]+)"', text)} - known):
    problems.append(f'setting "{key}": comfort_export.lua has it neither in MEANING nor in PRIVATE')
traces = code["comfort_uninstall.lua"].split("local Kit = ")[0]
for key in sorted({k for text in code.values() for k in re.findall(r'doc_settings:saveSetting\(\s*"(comfort_[a-z_]+)"', text)}):
    if key not in traces:
        problems.append(f'"{key}" is written into books, but the list at the top of comfort_uninstall.lua doesn\'t know it')
if base:
    old = {}
    for name in (git("ls-tree", "-r", "--name-only", base) or "").split():
        if name.endswith(".lua") and not name.startswith("tests/"):
            for key in KEY.findall(at_base(name) or ""):
                old[key] = name
    for key in sorted(set(old) - keys):
        problems.append(f'setting "{key}" ({old[key]} in {base}) is gone: who reads what people have stored?')
    for line in (git("diff", "--name-status", base, "--", "tests/exports") or "").splitlines():
        if line[0] != "A":
            problems.append(f"a frozen export was changed: {line.split()[-1]}")

# ---- what must not be in here ------------------------------------------------------
for path in ROOT.rglob("*"):
    parts = path.relative_to(ROOT).parts
    if path.is_file() and not {"dist", ".git", ".claude", "node_modules"} & set(parts):
        if path.suffix.lower() in {".ttf", ".otf", ".ttc", ".woff", ".woff2"}:
            problems.append(f"a font file: {'/'.join(parts)}. Comfort ships none")
        elif path.suffix in {".lua", ".md", ".sh", ".yml", ".py"} and re.search(r"(?<![\w}$.])/(Users|home)/[a-z]\w+/", path.read_text(encoding="utf-8")):
            problems.append(f"somebody's home folder is named in {'/'.join(parts)}")
stylua = shutil.which("stylua")
if not stylua:
    notes.append("stylua isn't installed: formatting not checked")
elif subprocess.run([stylua, "--check", "."], cwd=ROOT, capture_output=True).returncode:
    problems.append("formatting: run stylua .")

for note in notes:
    print("note:", note)
for problem in problems:
    print("GAP: ", problem)
print(f"{len(problems)} gaps" + (f", compared with {base}" if base else ""))
sys.exit(1 if problems else 0)
