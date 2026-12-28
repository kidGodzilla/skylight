from kit import Task
CATEGORY = 'reminders-calendar'
def make(r):
    name, thing = r.choice([('Marrowby boat jobs', 'boat'), ('Thistlecote stage jobs', 'stage'), ('Drumlochan cabin jobs', 'cabin')])
    items = r.sample(['tighten the hinges', 'oil the winch', 'replace the fuse', 'sand the bench', 'varnish the door', 'clear the drain', 'patch the canvas', 'test the lamp', 'grease the lock', 'coil the ropes'], r.randint(6, 8))
    n0, n1 = r.sample(range(3, 30), 2); what, near = r.choice([('brass screws', 'steel screws'), ('fence posts', 'post caps'), ('cup hooks', 'hook plates')])
    wrong, right, decoy = f'buy {n0} {what}', f'buy {n1} {what}', f'buy {n0} {near}'
    hot = r.sample(items, r.randint(1, 3)); was = r.choice([None, next(x for x in items if x not in hot)])   # One flagged from before
    both = ', '.join(f"'{x}'" for x in hot[:-1]) + (' and ' if len(hot) > 1 else '') + f"'{hot[-1]}'"
    say = r.choice([
        f"In Reminders, my {name} list: put a flag on {both}. And it says {n0} {what} but we need {n1}, so correct that.",
        f"The {thing} jobs list in Reminders, the one called {name}. {both[:1] + both[1].upper() + both[2:]}, {'those are' if len(hot) > 1 else 'that is'} urgent, can you flag {'them' if len(hot) > 1 else 'it'}? Also I miscounted the {what}, it's {n1} we want.",
        [f"Change the {what} one on my {name} reminders list to {n1} please.", f"And flag {both} on the same list."]])
    order, launch = r.sample([*items, wrong, decoy], len(items) + 2), r.random() < .6
    want = {**{x: x in hot or x == was for x in items}, right: False, decoy: False}
    def flag(b, x): b.script('on run a\ntell application "Reminders" to set flagged of (first reminder of list (item 1 of a) whose name is (item 2 of a)) to true\nend run', name, x)
    def setup(b):
        b.reminders(name, order)
        if was: flag(b, was)
        if launch: b.launch('Reminders')
    def check(b):
        o = b.script('on run a\nset o to ""\ntell application "Reminders"\nrepeat with r in reminders of list (item 1 of a)\nset o to o & (completed of r) & tab & (flagged of r) & tab & (name of r) & linefeed\nend repeat\nend tell\nreturn o\nend run', name)
        got, rows = {}, [l.split('\t', 2) for l in o.split('\n') if l.count('\t') >= 2]
        for done, f, x in rows:
            if done == 'true': return f'{x} was ticked off'
            got[' '.join(x.lower().split())] = f == 'true'
        if len(rows) != len(want): return f'{len(rows)} items on the list'
        return None if got == want else f'wrong: {[(x, f) for x, f in got.items() if want.get(x) != f]}'
    def solve(b):
        for x in hot: flag(b, x)
        b.script('on run a\ntell application "Reminders" to set name of (first reminder of list (item 1 of a) whose name is (item 2 of a)) to (item 3 of a)\nend run', name, wrong, right)
    return Task(r.choice(['Job list leftovers', 'Tool scraps']), say, setup, check, solve)
