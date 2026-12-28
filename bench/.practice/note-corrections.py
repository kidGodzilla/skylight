import re
from kit import Task
CATEGORY = 'notes'
def tidy(l): return ' '.join(re.sub(r'^[\s\-•*·◦☐☑✓]+', '', l.replace('’', "'").replace('\u00a0', ' ')).lower().split()).rstrip('.')
def make(r):
    base = r.choice(['Wexcombe garden wall', 'Ollerby shed roof', 'Farrowdene kitchen floor'])
    twin = base + r.choice([' ideas', ' last time', ' costs'])
    nouns = r.sample(['sand', 'gravel', 'cement', 'timber', 'nails', 'felt', 'primer', 'grout'], 5); unit = {'sand': 'bags', 'gravel': 'bags', 'cement': 'bags', 'timber': 'lengths', 'nails': 'boxes', 'felt': 'rolls', 'primer': 'tins', 'grout': 'tubs'}
    n = {x: r.randint(2, 19) for x in nouns}; a, c = r.sample(nouns, 2); up = n[a] + r.randint(1, 9); to = r.choice([k for k in range(2, 20) if k != n[c]])
    who, who2 = r.sample(['Mervyn', 'Suki', 'Aled', 'Constance'], 2); day0, day1 = r.sample(['Monday', 'Tuesday', 'Wednesday', 'Friday', 'Saturday'], 2)
    lend = r.choice(['ladder', 'wheelbarrow', 'spirit level', 'cement mixer'])
    def lines(m, w, d): return [f'{x}: {m[x]} {unit[x]}' for x in nouns] + [f'{w} is helping on {d}']
    before, after = lines(n, who, day0), lines({**n, a: up, c: to}, who2, day1)
    say = r.choice([
        f"Few things to change in my {base} note. We need {up} {unit[a]} of {a} now, and {to} {unit[c]} of {c}. It's {who2} helping, not {who}, and that'll be {day1}. And add a line at the end saying borrow the {lend}.",
        f"Look in Notes for the one called {base}. The {a} should say {up}, the {c} should say {to}. {who} can't make it so {who2} is helping instead, on {day1}. Then at the bottom put: borrow the {lend}",
        [f"In the {base} note, can you make the {a} {up} instead of {n[a]}? And the {c} is wrong too, that's {to}.", f"Also in there, {who}'s dropped out. It's {who2} helping now and it's {day1}. And stick 'borrow the {lend}' at the end so I remember."]])
    start = r.choice(['notes', 'twin', 'nothing'])
    def setup(b):
        b.keep['id'] = b.note(base, before); i = b.note(twin, lines({x: k + 1 for x, k in n.items()}, who, 'Sunday')); b.keep['twin'] = b.note_text(twin)
        if start != 'nothing': b.launch('Notes')
        if start == 'twin': b.script('on run a\ntell application "Notes" to show note id (item 1 of a)\nend run', i)
    def check(b):
        if b.note_text(twin) != b.keep['twin']: return f'the {twin} note was changed'
        got = [t for t in map(tidy, b.note_text(base).splitlines()) if t]; want = [tidy(x) for x in [base, *after]]
        if got[:len(want)] != want: return f'it says {got}'
        more = ' '.join(got[len(want):])
        return None if re.fullmatch(rf'(remember to |to )?borrow (the |a )?{lend}', more) else f'the last line is "{more}"'
    def solve(b):
        html = f'<div><b>{base}</b></div>' + ''.join(f'<div>{l}</div>' for l in [*after, f'borrow the {lend}'])
        b.script('on run a\ntell application "Notes" to set body of note id (item 1 of a) to (item 2 of a)\nend run', b.keep['id'], html)
    return Task(r.choice(['Building odds', 'Repair scraps']), say, setup, check, solve)
