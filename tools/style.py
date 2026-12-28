#!/usr/bin/env python3
"""Checks that the code explains itself: the rules are in docs/DEVELOPMENT.md, "Writing readable code".

    python3 tools/style.py                    every Lua file of the plugin
    python3 tools/style.py src/shared/comfort_kit.lua    one of them

It can tell whether an explanation is there, not whether it helps. That is for a reviewer.
"""
import pathlib
import re
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent

# Short names that everybody reads the same way: positions and sizes, loop counters, KOReader's own conventions.
SHORT_NAMES = {"_", "x", "y", "w", "h", "bb", "ui", "id", "ok", "i", "j", "_i", "_j", "T", "N_", "to", "by", "at"}

FUNCTION = re.compile(r"^(local )?function ([\w.:]+)\((.*?)\)|^(local )?([\w.]+) = function\((.*?)\)")
# A call that takes a Lua pattern, and its first argument
PATTERN_CALL = re.compile(r"""[:.](?:match|gmatch|gsub|find)\(\s*(?:[\w.\[\]()]+\s*,\s*)?("(?:[^"\\]|\\.)*"|'(?:[^'\\]|\\.)*')""")
MAGIC = re.compile(r"[%\[\]*+^$?]|\.[-*+]|^.\.$")
NAMES = [
    re.compile(r"\blocal (?!function\b)([\w, ]+?)\s*(?:=|$)"),
    re.compile(r"\bfor ([\w, ]+?) (?:in|=) "),
    re.compile(r"\bfunction ?[\w.:]*\(([\w, ]*)\)"),
]


def without_text(line):
    """The line without the contents of its strings and without its comment, so that words in them don't count."""
    line = re.sub(r'"(?:[^"\\]|\\.)*"|\'(?:[^\'\\]|\\.)*\'', '""', line)
    return re.sub(r"--.*", "", line)


def gives_something_back(lines, start):
    """Whether the function that begins at lines[start] returns a value itself, not only in a function inside it."""
    open_blocks = []
    for line in lines[start:]:
        code = without_text(line)
        for word in re.finditer(r"\b(function|if|do|repeat|end|until|return)\b(\s*[^\s;]*)", code):
            kind, following = word.group(1), word.group(2).strip()
            if kind in ("function", "if", "do", "repeat"):
                open_blocks.append(kind)
            elif kind in ("end", "until"):
                open_blocks.pop()
                if not open_blocks:
                    return False
            elif open_blocks.count("function") == 1 and following and not following.startswith("end"):
                return True
    return False


def comment_above(lines, number):
    """The block of comment lines directly above lines[number], as a list."""
    block = []
    while number > 0 and lines[number - 1].lstrip().startswith("--"):
        number -= 1
        block.insert(0, lines[number].strip())
    return block


def check(path):
    lines, found = path.read_text(encoding="utf-8").split("\n"), []

    def problem(number, text):
        found.append(f"{path.name}:{number + 1}: {text}")

    for number, line in enumerate(lines):
        function = FUNCTION.match(line)
        if function:
            private = bool(function.group(1) or function.group(4))
            name = function.group(2) or function.group(5)
            parameters = [p.strip() for p in (function.group(3) or function.group(6) or "").split(",") if p.strip()]
            block = comment_above(lines, number)
            if not block or not any(c.startswith("---") for c in block):
                problem(number, f"{name} has no description (--- above it)")
            elif not private:
                text = "\n".join(block)
                for parameter in parameters:
                    if not parameter.startswith("_") and not re.search(rf"---@param {re.escape(parameter)}\??\s+\S+", text):
                        problem(number, f"{name}: parameter {parameter} has no ---@param")
                if gives_something_back(lines, number) and "---@return" not in text:
                    problem(number, f"{name} returns something, but has no ---@return")
        if re.match(r"^local \w+ = [\w.]+:extend\(", line) and not any("---@class" in c for c in comment_above(lines, number)):
            problem(number, f"{line.split()[1]} has no ---@class with its fields")
        code = re.sub(r"\s--(?!\[).*$", "", line)
        for call in PATTERN_CALL.finditer(code):
            literal = call.group(1)[1:-1]
            plain = re.match(r"\s*,\s*[^,()]+,\s*true", code[call.end():])
            explained = re.search(r"\s-- \S", line) or comment_above(lines, number)
            if MAGIC.search(literal) and not plain and not explained:
                problem(number, f"pattern without an explanation: {literal}")
        code = without_text(line)
        for names in NAMES:
            for group in names.findall(code):
                for name in (n.strip() for n in group.split(",")):
                    if name and len(name) <= 2 and name not in SHORT_NAMES:
                        problem(number, f"unclear name: {name}")
    return found


if __name__ == "__main__":
    files = [ROOT / name for name in sys.argv[1:]] or sorted([*ROOT.glob("*.lua"), *(ROOT / "src").rglob("*.lua")])
    problems = [text for path in files for text in check(path)]
    print("\n".join(problems))
    print(f"{len(problems)} places need an explanation")
    sys.exit(1 if problems else 0)
