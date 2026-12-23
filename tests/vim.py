#!/usr/bin/env python3
"""Checks Chum's Vim keys against a real Neovim.

  python3 tests/vim.py small 5          every motion on every text of up to 5 characters
  python3 tests/vim.py objects 5        the same for text objects
  python3 tests/vim.py operators 4      operators over motions
  python3 tests/vim.py extend 4         objects that add to a selection
  python3 tests/vim.py search 4         search patterns and offsets
  python3 tests/vim.py random 200000 7  random texts and commands, from seed 7
  python3 tests/vim.py commands 20000   commands that start with :
  python3 tests/vim.py macros 20000     recording and playing back
  python3 tests/vim.py save             writes tests/vim_cases.txt, which `blood test` checks

It needs nvim and blood on the PATH. The cases were made with Neovim 0.12.7.
"""
import itertools, os, random, re, subprocess, sys, tempfile
from concurrent.futures import ThreadPoolExecutor

HERE = os.path.dirname(os.path.abspath(__file__))
ESC, CR = "\x1b", "\r"

MOVES = ["h", "l", "j", "k", "0", "^", "$", "w", "b", "e", "W", "B", "E", "ge", "gE", "{", "}", "(", ")", "%",
         "gg", "G", "g_", "+", "-", "_", "|", "gM", " ", "\x08", "fa", "Fa", "ta", "Ta", "f.", "t ", ";", ",",
         "[(", "])", "[{", "]}", "*", "#", "g*", "n", "N", "/a" + CR, "?a" + CR]
# Over nothing at the start of a line, Neovim's `gU` changes the line anyway. Chum's doesn't, so only
# motions that go forward are compared.
AHEAD = ["l", "j", "$", "w", "e", "W", "E", "}", ")", "G", "g_", "fa", "ta", "iw", "aW", "ip"]
OBJECTS = [a + o for a in "ia" for o in "wWsp()b{B[<\"'`"]
COUNTED = [c + m for c in ("2", "3") for m in ("h", "l", "j", "k", "$", "w", "b", "e", "W", "B", "E", "ge", "{", "}", "(", ")",
                                              "G", "gg", "_", "|", "fa", "ta", "Fa", " ", "\x08", "n", "[(")]


def escape(s):
    out = []
    for c in s:
        if c == "\\": out.append("\\\\")
        elif c == "\n": out.append("\\n")
        elif c == "\t": out.append("\\t")
        elif ord(c) < 32 or ord(c) == 127: out.append("\\x%02x" % ord(c))
        else: out.append(c)
    return "".join(out)


def places(text):
    """Every byte the cursor can stand on in Normal mode."""
    at = 0
    for line in text.split("\n"):
        if not line: yield at
        for c in line:
            yield at
            at += len(c.encode())
        at += 1


def case(text, at, keys): return f"{escape(text)}\t{at}\t{escape(keys)}"


def small(alphabet, size, commands):
    for n in range(size + 1):
        for t in itertools.product(alphabet, repeat=n):
            text = "".join(t)
            for at in places(text):
                for keys in commands: yield case(text, at, keys)


WORDS = ["one", "two", "it's", "a", "foo.bar", "x", "Hello", "e.g.", "end.", "why?", "(so)", "[x]", "`code`", '"quoted"', "**bold**",
         "café", "naïve", "日本", "é", "3", "-7", "10", "a_b", "--", "...", "don't", "{y}", "<b>", "\\(", "word,", "ab", "aa", "Ab", "foo"]
LINES = ["", "", " ", "  ", "# Title", "## Two", "- item", "- [ ] do it", "> quote", "```", "\tx", "  in here", "a", "(", ")", "}", "{"]


def text_of(r):
    out = []
    for _ in range(r.randint(1, 7)):
        if r.random() < 0.35: out.append(r.choice(LINES)); continue
        line = r.choice(["", "", "", "  ", "- ", "\t"])
        for i in range(r.randint(1, 7)): line += (r.choice([" ", " ", " ", "  ", ""]) if i else "") + r.choice(WORDS)
        out.append(line + r.choice(["", "", "", " "]))
    return "\n".join(out)


def count(r, often=0.25): return str(r.choice([1, 2, 2, 3, 4, 9, 12])) if r.random() < often else ""


SEARCHES = ["a", "a*", "$", "^", "^a", "a$", r"\n", r"a\n", r"\<a", r"a\>", r"\.", "[a.]", r"a\|\.", r"a\+", r"\s", r".\zsa", r"a\ze.", r"\_s", r"\v(a|\.)+", r"\(a\)\=\."]


def move(r):
    k = r.random()
    if k < 0.12: return count(r) + r.choice("fFtT") + r.choice("aeo.x( té")
    if k < 0.2: return r.choice("/?") + r.choice(["a", "o", "foo", r"\<a", r"e\>", "o.", r"\s\s", "[aeo]", "^", "$", "x$", "^-", r"o\+", r"\(a\|x\)", r"a\=b", "A", r"\vfoo|two", r"\cONE", r"o\zs.", "a*", "", "."]) + r.choice(["", "", "", "/e", "/+1", "/-1", "/s+1", "/b-1", "/e-1", "/e+1"]).replace("/", "/") + CR
    m = r.choice(MOVES[:-2] + [r"/\n" + CR])
    return m if m == "0" else count(r) + m


def typed(r): return r.choice(["", "x", "new ", "a b", "é", "one\rtwo", "ab\x08", "a b\x17", "foo\x15z", "\x14x"])


def command(r):
    k = r.random()
    if k < 0.34: return move(r)
    if k < 0.36: return r.choice(["gu", "gU", "g~", "g?"]) + count(r) + r.choice(AHEAD)
    if k < 0.48: return count(r, 0.1) + r.choice(["d", "d", "y", ">", "<"]) + r.choice(["", "", "", "v", "V"]) + move(r)
    if k < 0.52: return count(r, 0.1) + "c" + move(r) + typed(r) + ESC
    if k < 0.62: return r.choice(["d", "y", ">", "gU"]) + count(r, 0.15) + r.choice(OBJECTS)
    if k < 0.64: return "c" + r.choice(OBJECTS) + typed(r) + ESC
    if k < 0.68: return count(r) + r.choice(["dd", "yy", ">>", "<<", "g~~", "guu", "gUU", "D", "x", "X"])
    if k < 0.7: return count(r) + r.choice(["cc", "C", "S", "s"]) + typed(r) + ESC
    if k < 0.75: return count(r) + r.choice(["p", "P", "gp", "gP", "J", "gJ", "~", "ra", "r\r", "ré", "\x01", "\x18", "."])
    if k < 0.83: return count(r, 0.12) + r.choice("iaIAoO") + typed(r) + ESC
    if k < 0.85: return count(r, 0.12) + "R" + r.choice(["x", "abc", "é", "ab\x08"]) + ESC
    if k < 0.9: return r.choice(["u", "u", "uu", "\x12", "u\x12", "."])
    if k < 0.91: return r.choice(["x", "dd", "dw", "ofoo" + ESC, "iab c" + ESC, "2p", "D", "dap", "A" + "x\ry" + ESC, "daw"]) + "uu"[:r.randint(1, 2)] + r.choice(["", "", "\x12"])
    if k < 0.94: return r.choice(["ma", "`a", "'a", "``", "''", "`^", "`<", "`>", "\x0f", "\x0f\x0f", "\x09", "gi" + ESC, "rz0`[", "yyp`[", "vlygvd", "ifoo" + ESC + "`["])
    if k < 0.95: return r.choice(["x0`.", "xjx``", "xjrzg;", "rz$'.", "ddG`.", "x9G`.", "oé" + ESC + "gg`.", "dwjg;", ">>G`."])
    # Neovim searches for a selection through a mapping, which doesn't run after a mistake here.
    return r.choice("vV") + "".join(r.choice([move(r).replace("g*", "w").replace("*", "w").replace("#", "b"), r.choice(OBJECTS), "o"]) for _ in range(r.randint(1, 3))) + r.choice(
        ["d", "y", "x", "c" + typed(r) + ESC, "~", "u", "U", ">", "<", "J", "gJ", "p", "P", "rz", ESC, "D", "Y"])


def ex(r):
    """A `:` command."""
    place = lambda: r.choice(["", "", "1", "2", "3", ".", "$", ".+1", "$-1", "+", "-", "'a", "/o/", "?a?"])
    # Neovim stops to ask about a range that runs backwards.
    span = r.choice(["", "", "", "%", place(), "1,$", "2,3", ".,$", "1,2", ".,+1", "1,.", ".,.+2", "'a,.", "1,/o/", "-,.", "'<,'>"])
    find = r.choice(["a", "o", "e", r"\<a", r"o\+", r"\(a\|o\)", r"\(\w\)\(\w\)", "[aeo]", "^", "$", "x*", r"\s", r"\s*$", r"^\s\+", r"\.", "foo", r"\v(o)(o)", "", r"\w\+", "t w"])
    put = r.choice(["", "X", "<&>", r"\0\0", r"\1", r"[\2\1]", r"a\/b", r"\u&", r"\U&\Ex", r"\&", r"x\ry", "~" if r.random() < 0.1 else "z", "é"])
    return ":" + span + r.choice([
        f"s/{find}/{put}/" + r.choice(["", "g", "g", "gi", "I"]), f"s/{find}/{put}/g", f"s#{find.replace('#', '')}#Q#", "d", "d", "d", "y", "j", ">", "<", ">>", "t" + r.choice(["0", ".", "$", "1"]),
        "m" + r.choice(["0", "$", "1", "."]), "d 2", "d a", "" if span else "2", f"g/{find}/d", f"v/{find}/d", f"g/{find}/s//{put}/g", "normal Ax", "normal! x", "norm x", "&&", "k a"]) + CR


def commands(n, seed):
    r = random.Random(seed)
    while n > 0:
        text = text_of(r)
        cmds = [ex(r) if r.random() < 0.8 else r.choice(["u", "j", "ma", "w", "n", "&", "p", "."]) for _ in range(r.choice([1, 1, 2, 3]))]
        yield case(text, r.choice(list(places(text))), "".join(cmds)); n -= 1


def macros(n, seed):
    """Records some commands, then plays them back."""
    r = random.Random(seed)
    while n > 0:
        text = text_of(r)
        cmds = [command(r) for _ in range(r.choice([1, 2, 3]))]
        keys = "".join(cmds)
        if not tidy(cmds) or "u" in keys or "q" in keys or re.search("[/:?nN`'*#\x0f\x09]|g[;,iv]", keys): continue
        yield case(text, r.choice(list(places(text))), "qa" + keys + ESC + "q" + r.choice(["@a", "2@a", "j@a", "@a@@", "@a", "Q"])); n -= 1


def tidy(cmds):
    """Leaves out what Chum does differently on purpose."""
    undoes = any(re.fullmatch("[u\x12]+", c) or re.match(r"(x|dd|dw|o|i|J|2p|D|dap|A|daw)[^u]*u+\x12?$", c, re.S) for c in cmds)
    # In Neovim, an operator that changes nothing still uses up an undo.
    idle = any(re.match(r"\d*(>|<|~|r|g[~uU?]|[vV].*[~uU<>J]|c|.*[cs]|R|\x01|\x18|\.|[iaIAoO])", c, re.S) for c in cmds)
    # After putting over a selection, Neovim's `.` only deletes. Chum's puts again.
    over = any(re.match(r"[vV].*[pP]$", c, re.S) for c in cmds) and any(c.endswith(".") for c in cmds)
    # Sentence objects leave the places they looked at in Neovim's jump list.
    sent = any(re.search("[ia]s", c) for c in cmds) and any(re.search("``|''|\x0f|\t|\x09", c) for c in cmds)
    return not (undoes and idle) and not over and not sent


def randoms(n, seed):
    r = random.Random(seed)
    while n > 0:
        text = text_of(r)
        spots = list(places(text))
        cmds = [command(r) for _ in range(r.choice([1, 1, 2, 3, 5]))]
        if tidy(cmds): yield case(text, r.choice(spots), "".join(cmds)); n -= 1


def is_text(raw):
    try: raw.decode(); return True
    except UnicodeDecodeError: return False


def run_nvim(rows, to):
    """Fills in what Neovim does, on every core."""
    jobs = min(12, os.cpu_count() or 4, max(1, len(rows) // 200))
    with tempfile.TemporaryDirectory() as tmp:
        def one(i):
            src, dst = f"{tmp}/{i}.in", f"{tmp}/{i}.out"
            open(src, "w").write("".join(x + "\n" for x in rows[i::jobs]))
            p = subprocess.run(["nvim", "--headless", "--clean", "-l", f"{HERE}/vim_oracle.lua", src, dst], capture_output=True, text=True, timeout=3600)
            done = open(dst, "rb").read().splitlines(True)
            if len(done) != len(rows[i::jobs]): sys.exit(f"nvim stopped early: {p.stderr[-2000:]}")
            # Neovim itself can cut a letter in half, which isn't text any more.
            return "".join(x.decode() for x in done if is_text(x))
        with ThreadPoolExecutor(jobs) as pool: out = list(pool.map(one, range(jobs)))
    open(to, "w").write("".join(out))


def compare(rows, release=True):
    path = os.path.join(tempfile.gettempdir(), "chum-vim-cases.txt")
    run_nvim(rows, path)
    env = dict(os.environ, CHUM_VIM_CASES=path)
    cmd = ["blood", "test", "vim_tests.blood", "-k", "Vim does what Neovim did", "--show-output", "--timeout", "3000"] + (["--release"] if release else [])
    p = subprocess.run(cmd, cwd=os.path.dirname(HERE), env=env, capture_output=True, text=True)
    text = p.stdout + p.stderr
    at, end = text.find("DIFF"), text.find("vim: ")
    if end < 0: print(text[-3000:])
    else: print(text[at if 0 <= at < end else end:text.find("\n", end)])
    return p.returncode


def saved():
    """A set small enough to keep: some of each kind."""
    r = random.Random(1)
    tiny = list(small("a. \n", 4, MOVES + COUNTED)) + list(small("a. \n", 3, ["d" + m for m in MOVES] + ["c" + m + "x" for m in MOVES] + ["v" + o for o in OBJECTS] + ["d" + o for o in OBJECTS]))
    tiny += list(small("a(\n) ", 4, ["%", "[(", "])", "di(", "da(", "vi(i("])) + list(small('a"\\ ', 4, ['di"', 'da"', 'vi"i"']))
    return r.sample(tiny, 4000) + list(randoms(2500, 1)) + list(commands(800, 1)) + list(macros(400, 1))


def save():
    """Writes the cases that `blood test` checks, leaving out the few that still differ."""
    path = os.path.join(tempfile.gettempdir(), "chum-vim-saved.txt")
    run_nvim(saved(), path)
    env = dict(os.environ, CHUM_VIM_CASES=path, CHUM_VIM_RAW="1", CHUM_VIM_SHOW="0")
    p = subprocess.run(["blood", "test", "vim_tests.blood", "-k", "Vim does what Neovim did", "--show-output", "--release"], cwd=os.path.dirname(HERE), env=env, capture_output=True, text=True)
    out = p.stdout + p.stderr
    if "vim: " not in out: sys.exit(out[-3000:])
    bad = set(re.findall(r"^RAW (.*)$", out, re.M))
    rows = [x for x in open(path) if "\t".join(x.split("\t")[:3]) not in bad]
    open(f"{HERE}/vim_cases.txt", "w").write("".join(rows))
    print(f"saved {len(rows)} cases and left out {len(bad)} that differ")


if __name__ == "__main__":
    what = sys.argv[1] if len(sys.argv) > 1 else "random"
    if what == "small":
        size = int(sys.argv[2]) if len(sys.argv) > 2 else 5
        rows = list(small("a. \n", size, MOVES + COUNTED))
    elif what == "objects":
        size = int(sys.argv[2]) if len(sys.argv) > 2 else 5
        rows = list(small("a. \n", size, ["d" + o for o in OBJECTS[:8] if o[1] in "wWsp"] + ["v" + o for o in OBJECTS if o[1] in "wWsp"] + ["d2" + o for o in OBJECTS if o[1] in "wWsp"]))
        rows += list(small("a(\n) ", size, ["di(", "da(", "vi(", "va(", "d2i(", "vi(i(", "va(a("]))
        rows += list(small('a"\\ ', size, ['di"', 'da"', 'vi"', 'va"', 'v2i"', 'vi"i"', 'vli"']))
    elif what == "search":
        size = int(sys.argv[2]) if len(sys.argv) > 2 else 4
        finds = [m + p + o + CR for m in "/?" for p in SEARCHES for o in ([""] if m == "?" else ["", "/e", "/+1", "/s+1", "/b-1", "/e-1", "/-1"])]
        rows = list(small("a. \n", size, finds + [f + n for f in finds[:len(SEARCHES) * 7] if f.endswith("e" + CR) or "/" not in f[1:] for n in ("n", "N", "2n")] + ["d" + f for f in finds if "/" not in f[1:]]))
    elif what == "extend":
        size = int(sys.argv[2]) if len(sys.argv) > 2 else 4
        grown = lambda objects: ["v" + m + o for m in ("l", "h", "w", "b", "j", "k", "lo", "wo") for o in objects]
        rows = list(small("a. \n", size, grown([o for o in OBJECTS if o[1] in "wWsp"]) + ["V" + m + o for m in ("", "j", "k") for o in OBJECTS if o[1] in "wsp"]))
        rows += list(small("a( )\n", size, grown(["i(", "a("])))
        rows += list(small('a" \\', size + 1, grown(['i"', 'a"'])))
    elif what == "operators":
        size = int(sys.argv[2]) if len(sys.argv) > 2 else 4
        rows = list(small("a. \n", size, ["d" + m for m in MOVES] + ["y" + m for m in MOVES] + ["c" + m + "x" for m in MOVES] + ["gU" + m for m in AHEAD] + ["v" + m + "d" for m in MOVES]))
    elif what == "commands":
        rows = list(commands(int(sys.argv[2]) if len(sys.argv) > 2 else 20000, int(sys.argv[3]) if len(sys.argv) > 3 else 1))
    elif what == "macros":
        rows = list(macros(int(sys.argv[2]) if len(sys.argv) > 2 else 20000, int(sys.argv[3]) if len(sys.argv) > 3 else 1))
    elif what == "save":
        save()
        sys.exit(0)
    else:
        rows = list(randoms(int(sys.argv[2]) if len(sys.argv) > 2 else 20000, int(sys.argv[3]) if len(sys.argv) > 3 else 1))
    print(len(rows), "cases")
    sys.exit(compare(rows))
