#!/usr/bin/env python3
"""The gap check that needs no thinking: what a person forgets and a script can count. Seconds, no KOReader, only Python.

    python3 tools/gate.py               against origin/main (or main)
    python3 tools/gate.py v0.0.2        against a release

It exits with 1 if something is missing. It can't tell whether a change is good: that is what the board is for.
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


LUA = sorted(p.name for p in ROOT.glob("*.lua"))
code = {name: read(name) for name in LUA}
base = next((b for b in (sys.argv[1:] or ["origin/main", "main"]) if git("rev-parse", "--verify", "-q", b + "^{commit}")), None)
if sys.argv[1:] and not base:
    sys.exit(f"gate: there is no {sys.argv[1]} in this repository")
if not base:
    notes.append("no git history here: nothing compared with an older version")
at_base = lambda path: git("show", f"{base}:{path}") if base else None

# ---- papers ---------------------------------------------------------------
dev = read("docs/DEVELOPMENT.md")
for name in LUA:
    if name != "_meta.lua" and f"`{name}`" not in dev:
        problems.append(f"{name} isn't in the table of files in docs/DEVELOPMENT.md")
runners = read("tests/run.sh") + read("tools/test.sh")
for test in sorted(p.stem for p in (ROOT / "tests").glob("*.lua")):
    if test != "driver":
        if not re.search(rf"\b{test}\b", runners):
            problems.append(f"tests/{test}.lua is run by neither tests/run.sh nor tools/test.sh")
        if f"`{test}`" not in dev:
            problems.append(f"tests/{test}.lua isn't in the table of tests in docs/DEVELOPMENT.md")
for page in ROOT.rglob("*.md"):
    if {"dist", ".git", "node_modules"} & set(page.relative_to(ROOT).parts):
        continue
    for link in re.findall(r"\]\((?!https?:|mailto:|#)([^)#\s]+)", page.read_text(encoding="utf-8")):
        if not (page.parent / link).exists():
            problems.append(f"{page.relative_to(ROOT)}: broken link to {link}")

# ---- the reader's data -------------------------------------------------------
KEY = re.compile(r'K\.(?:set|get)\(\s*"([a-z_]+)"')
keys = {key for text in code.values() for key in KEY.findall(text)}
known = set(re.findall(r"^    ([a-z_]+) = ", code["comfort_export.lua"], re.M))
for key in sorted({k for text in code.values() for k in re.findall(r'K\.set\(\s*"([a-z_]+)"', text)} - known):
    problems.append(f'setting "{key}": comfort_export.lua has it neither in MEANING nor in PRIVATE')
traces = code["comfort_uninstall.lua"].split("local K = ")[0]
for key in sorted({k for text in code.values() for k in re.findall(r'doc_settings:saveSetting\(\s*"(comfort_[a-z_]+)"', text)}):
    if key not in traces:
        problems.append(f'"{key}" is written into books, but the list at the top of comfort_uninstall.lua doesn\'t know it')
if base:
    old = {}
    for name in (git("ls-tree", "--name-only", base) or "").split():
        if name.endswith(".lua"):
            for key in KEY.findall(at_base(name) or ""):
                old[key] = name
    for key in sorted(set(old) - keys):
        problems.append(f'setting "{key}" ({old[key]} in {base}) is gone: who reads what people have stored?')
    for line in (git("diff", "--name-status", base, "--", "tests/exports") or "").splitlines():
        if line[0] != "A":
            problems.append(f"a frozen export was changed: {line.split()[-1]}")

# ---- the change files ----------------------------------------------------------
changed = set((git("diff", "--name-only", base) or "").split() + (git("ls-files", "-o", "--exclude-standard") or "").split()) if base else set()
for page in sorted((ROOT / "docs/changes").glob("*.md")):
    path = str(page.relative_to(ROOT))
    if page.name == "TEMPLATE.md" or (base and path not in changed):
        continue
    part = dict(re.findall(r"^## (.+?)\n(.*?)(?=^## |\Z)", page.read_text(encoding="utf-8"), re.M | re.S))
    wanted = re.findall(r"^- \*\*(R\d+)\*\*", part.get("Requirements", ""), re.M)
    rows = [r for r in part.get("Tests", "").splitlines() if re.match(r"\|\s*T\d", r)]
    if not wanted:
        problems.append(f"{path}: no requirements")
    for r in wanted:
        if not any(re.search(rf"\b{r}\b", row) for row in rows):
            problems.append(f"{path}: {r} has no test")
    for row in part.get("Blast radius", "").splitlines()[2:]:
        cells = [c.strip() for c in row.strip().strip("|").split("|")]
        if len(cells) > 2 and cells[0] and not set(cells[0]) <= set("-: ") and not (cells[1] and cells[2]):
            problems.append(f"{path}: blast radius left open: {cells[0]}")
if git("branch", "--show-current") in ("main\n", "personal\n") and changed:
    notes.append("you are on " + git("branch", "--show-current").strip() + ": changes belong on a branch of their own")

# ---- what must not be in here ------------------------------------------------------
for path in ROOT.rglob("*"):
    parts = path.relative_to(ROOT).parts
    if path.is_file() and not {"dist", ".git", "node_modules"} & set(parts):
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
