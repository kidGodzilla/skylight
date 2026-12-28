import re
from kit import Task
CATEGORY = 'reminders-calendar'
SETS = {'Fennick hut weekend': ['book the ferry', 'charge the lanterns', 'air the sleeping bags', 'buy firelighters', 'borrow the big stove', 'pack the maps', 'ring the farmer', 'fix the tent pole', 'find the head torches', 'wash the flasks', 'print the tide table'],
        'Skerrow play costumes': ['hem the cloak', 'dye the tights', 'find a top hat', 'sew on the buttons', 'paint the shield', 'iron the ruffs', 'return the wigs', 'mend the crown', 'measure the giant', 'order more felt', 'polish the boots'],
        'Brindlemoor hall clearout': ['stack the chairs', 'empty the urn', 'label the boxes', 'sweep the stage', 'take the piano stool back', 'count the cups', 'bag up the curtains', 'sort the lost property', 'defrost the freezer', 'unscrew the shelf', 'hand in the keys']}
def norm(s): return re.sub(r'\bthe\b|\ba\b', '', s.lower()).split()
def make(r):
    name = r.choice(list(SETS)); xs = r.sample(SETS[name], 11); k = r.randint(2, 5); m = r.randint(1, 3)
    start, new = xs[:-m], xs[-m:]; done = start[:k]; before = start[k:k + r.randint(0, 2)]; order = r.sample(start, len(start))
    past = lambda xs: ', '.join(f"'{x}'" for x in xs[:-1]) + (' and ' if len(xs) > 1 else '') + f"'{xs[-1]}'"
    say = r.choice([
        f"On my {name} list in Reminders, tick off {past(done)}. And add {past(new)}.",
        f"Good news, we got loads done. In the {name} reminders you can cross off {past(done)}. And while I think of it, put {past(new)} on there too.",
        [f"Can you add {past(new)} to {name}? It's a list in Reminders.", f"Right, and these ones are done now so check them off: {', '.join(done)}."]])
    launch = r.random() < .6
    want = sorted((norm(x), x in done or x in before) for x in xs)
    def tick(b, x): b.script('on run a\ntell application "Reminders" to set completed of (first reminder of list (item 1 of a) whose name is (item 2 of a)) to true\nend run', name, x)
    def setup(b):
        b.reminders(name, order)
        for x in before: tick(b, x)
        if launch: b.launch('Reminders')
    def check(b):
        got = sorted((norm(x), d) for x, d in b.reminders_state(name).items())
        return None if got == want else f'the list is {[(" ".join(x), d) for x, d in got if (x, d) not in want]} different, and lacks {[(" ".join(x), d) for x, d in want if (x, d) not in got]}'
    def solve(b):
        for x in done: tick(b, x)
        for x in new: b.script('on run a\ntell application "Reminders" to make new reminder at end of list (item 1 of a) with properties {name:item 2 of a}\nend run', name, x)
    return Task(r.choice(['List leftovers', 'Weekend scraps']), say, setup, check, solve)
