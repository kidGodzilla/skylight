import datetime
from kit import Task
CATEGORY = 'files'
def make(r):
    who = r.choice(['Nadia', 'Uncle Bern', 'Rosalind', 'Teo and Marta'])
    folder, stem, thing = r.choice([(f'Toast for {who}', 'toast', 'toast'), (f'Speech for {who}', 'speech', 'speech'), (f'Poem for {who}', 'poem', 'poem')])
    ext, n = r.choice(['txt', 'rtf']), r.randint(4, 6)
    numbered = r.random() < .5
    if numbered:      # 10 comes after 9, though it is listed before 2
        last, mark = r.choice([10, 11, 12]), r.choice(['v', 'draft ', '']); nums = sorted(r.sample(range(1, last), n - 1)) + [last]
        names = [f'{stem} {mark}{i}' for i in nums]
    else:             # Only the dates tell
        names = r.sample([stem, f'{stem} final', f'{stem} final final', f'{stem} new', f'{stem} shorter', f'{stem} use this one', f'{stem} copy'], n)
    day0 = datetime.datetime(2026, r.randint(8, 10), r.randint(1, 9), 10, 15); gaps = sorted(r.sample(range(0, 40), n))
    made = {f'{x}.{ext}': (day0 + datetime.timedelta(days=g, minutes=17 * g)).timestamp() for x, g in zip(names, gaps)}
    newest = f'{names[-1]}.{ext}'
    first, name = r.sample(['To print', 'Read this', 'The one', 'For the day'], 2)
    old = r.choice(['Old versions', 'Earlier goes', 'Not these'])
    also, there = r.choice(['who is coming.txt', 'parking.txt']), r.random() < .4
    which = f'the latest version of the {thing}' if numbered else f'whichever {thing} I changed last'
    say = r.choice([
        f"There are far too many versions of my {thing} in the {folder} folder. Take {which} and rename it {name}, and put all the older ones in a folder in there called {old}.",
        f"In {folder}, find {which} and call it {first}. Actually no, call it {name}. Then the other versions can all go in a folder called {old}, inside the same one.",
        [f"In my {folder} folder, can you rename {which} to '{name}'?", f"Thanks. Now the older versions, stick those in a folder called {old} in there so they're out of my sight."]])
    front = r.random() < .5
    def setup(b):
        for i, (x, t) in enumerate(made.items()):
            words = f'Good evening everyone. This is go number {i + 1} at a few words for {who}.'
            b.rich(x, f'<p>{words}</p>') if ext == 'rtf' else b.write(x, words + '\n')
            b.date(x, t)
        b.write(also, 'Dot, Alan, the two Marks\n')
        if there: b.write(f'{old}/{stem} notes.txt', 'jokes to avoid\n')
        b.keep['was'] = {x: b.digest(x) for x in [*made, also]}
        if front: b.open()
    def check(b):
        was, now = b.keep['was'], {f.lower(): f for f in b.files()}
        want = {also.lower(): also, **{f'{old}/{x}'.lower(): x for x in made if x != newest}}
        for f, x in want.items():
            if f not in now: return f'{f} is not there'
            if b.digest(now.pop(f)) != was[x]: return f'{f} was changed'
        if there and not now.pop(f'{old}/{stem} notes.txt'.lower(), None): return 'something already in the old folder has gone'
        if len(now) != 1: return f'left over: {sorted(now)}'
        f = next(iter(now.values()))
        if f.lower() not in (name.lower(), f'{name}.{ext}'.lower(), f'{name}.{ext}.{ext}'.lower()): return f'the newest is called {f}'
        return None if b.digest(f) == was[newest] else 'the wrong one was renamed'
    def solve(b):
        b.rename(newest, f'{name}.{ext}')
        for x in made:
            if x != newest: b.rename(x, f'{old}/{x}')
    return Task(folder, say, setup, check, solve)
