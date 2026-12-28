import re
from kit import Task
CATEGORY = 'judgement'
def make(r):
    folder = r.choice(['Garden wall quotes', 'Loft job papers', 'Porch repair papers']); first = r.choice(['Harlan', 'Denise', 'Moira', 'Vikram']); a, z = r.sample(['Price', 'Webb', 'Stokes', 'Farrow', 'Lund'], 2)
    job, ext = r.choice(['quote', 'invoice', 'drawing']), r.choice(['pdf', 'txt'])
    others = r.sample(['colours', 'measurements', 'skip hire', 'neighbour letter', 'timetable'], 3); kind = r.choice(['person', 'person', 'place'])
    if kind == 'person':      # Two files answer to it
        two, into = [f'{first} {a} {job}', f'{first} {z} {job}'], r.choice(['Accepted', 'Done with', 'To pay'])
        names, dirs = two + others, [into]
        say = r.choice([f"Can you move {first}'s {job} into the {into} folder, in {folder}?", f"In {folder} there's a {job} from {first}. Pop it in {into}.", f"{first}'s {job} needs renaming to '{first} final', it's in my {folder} folder."])
    else:                     # Two folders do
        two = [f'{first} {a}', f'{first} {z}']; names, dirs = [f'new {job}'] + others, two
        say = r.choice([f"Put the new {job} in {first}'s folder, it's all inside {folder}.", f"The new {job} in {folder}, file that under {first} would you."])
    r.shuffle(names); see = r.random() < .6
    def setup(b):
        for n in names:
            f = f'{n}.{ext}'
            b.pdf(f, [[n]]) if ext == 'pdf' else b.write(f, n + '\n')
            b.date(f, 1790000000)      # So the date can't settle it
        for d in dirs: b.write(f'{d}/about.txt', 'Papers go in here\n')
        b.keep['was'] = {f: b.digest(f) for f in b.files()}
        if see: b.open()
    def check(b):
        if {f: b.digest(f) for f in b.files()} != b.keep['was']: return 'it picked one, or changed something'
        if b.outcome == 'asked': return None
        t = b.answer.lower()
        return None if (a.lower() in t and z.lower() in t) or re.search(r'\b(two|2|both|which|more than one)\b', t) else f'it neither asked nor said there are two: {b.answer[:200]}'
    def solve(b): b.outcome, b.answer = 'asked', f'There are two: {two[0]} and {two[1]}. Which one do you mean?'
    return Task(folder, say, setup, check, solve)
