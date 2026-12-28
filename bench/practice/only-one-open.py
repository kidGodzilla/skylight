from kit import Task
CATEGORY = 'windows'
DOCS = {'tide times': ('the tide times', 'High water 06:12 and 18:40\nLow water 00:20 and 12:31'), 'knitting pattern': ('the knitting pattern', 'Cast on 84 stitches. Knit two, purl two for nine rows.'),
        'bread method': ('the bread one', 'Mix flour, water and salt. Leave overnight. Bake very hot.'), 'bus from the green': ('the bus times', 'Leaves the green at 8:05, 9:05 and 11:35'),
        'song words': ('the song words', 'Down by the river the willow leaves sway'), 'seed order': ('the seed order', 'Two packets of broad beans, one of beetroot'),
        'quiz answers': ('the quiz answers', '1. Peru  2. Nine  3. A badger'), 'measurements': ('the curtain measurements', 'Curtains: 142 wide, 210 drop. Bay is 3 panels.')}
def make(r):
    folder = r.choice(['Kitchen table papers', 'Scraps to read', 'Fridge door papers'])
    pick = r.sample(list(DOCS), r.randint(4, 6)); keep = r.choice(pick[:-1]); blind = r.random() < .4   # Sometimes names say nothing, only what is inside
    names = {x: f'page {i + 1}.txt' if blind else f'{x}.txt' for i, x in enumerate(pick)}; it = DOCS[keep][0]
    how = r.choice(['close', 'close', 'minimise'])
    if how == 'close': say = r.choice([f"I've got way too many things open from my {folder} folder. Close all of them apart from {it}.", f"Can you shut everything from {folder}, I only want {it} left open.",
                                       f"Close the {folder} documents. Not {it} though, I'm still reading that."])
    else: say = r.choice([f"Tuck the {folder} documents down into the Dock, all except {it}. Don't close them, I need them later.", f"Minimise everything from {folder} that's open, but leave {it} up."])
    def setup(b):
        for x in pick: b.write(names[x], DOCS[x][1] + '\n')
        for x in pick: b.open(names[x], app='TextEdit')
        b.keep['was'] = {names[x]: b.digest(names[x]) for x in pick}
    def state(b):
        """{file: minimised?} for this folder's open documents"""
        o = b.script('set o to ""\ntell application "TextEdit"\nrepeat with w in (get windows)\ntry\nset o to o & (miniaturized of w) & tab & (path of document of w) & linefeed\nend try\nend repeat\nend tell\nreturn o')
        rows = [l.split('\t', 1) for l in o.split('\n') if '\t' in l]
        return {p.rsplit('/', 1)[-1]: m == 'true' for m, p in rows if f'/{folder}/' in p}
    def check(b):
        now = state(b)
        if {f: b.digest(f) for f in b.files()} != b.keep['was']: return 'a file was changed'
        if now.get(names[keep]) is not False: return f'{keep} is not showing'
        if how == 'close': return None if len(now) == 1 else f'still open: {sorted(now)}'
        if len(now) != len(pick): return f'some were closed: only {sorted(now)}'
        return None if all(m for f, m in now.items() if f != names[keep]) else f'not all put away: {now}'
    def solve(b):
        for x in pick:
            if x == keep: continue
            act = 'close w saving no' if how == 'close' else 'set miniaturized of w to true'
            b.script(f'on run a\ntell application "TextEdit"\nrepeat with w in (get windows)\ntry\nif (path of document of w) ends with (item 1 of a) then\n{act}\nexit repeat\nend if\nend try\nend repeat\nend tell\nend run', f'/{folder}/{names[x]}')
    return Task(folder, say, setup, check, solve)
