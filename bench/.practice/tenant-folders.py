import re
from kit import Task
CATEGORY = 'files'
DOCS = ['deposit receipt', 'boiler check', 'inventory', 'keys signed for', 'rent letter', 'damp photo', 'parking permit', 'reference', 'meter reading', 'broken blind', 'move in list', 'contents cover']
LOOSE = ['bin days.txt', 'noise rules.pdf', 'front door code change.txt', 'gutter quote.pdf', 'hallway.png']
def make(r):
    folder = r.choice(['Harbour Row lets', 'Mill Lane flats', 'Quayside rooms', 'Tannery flats'])
    people = r.sample(['Okoro', 'Petrov', 'Lindqvist', 'Dunmore', 'Castellano', 'Yilmaz', 'Abara'], 3)
    if r.random() < .5: people[:2] = ['Marsh', 'Marshall']   # One name inside the other
    r.shuffle(people)
    shape = r.choice([lambda p, d: f'{p} {d}', lambda p, d: f'{d} - {p}', lambda p, d: f'{d} ({p})'])
    docs, own, k = r.sample(DOCS, 11), {}, 0
    for p, n in zip(people, r.sample([3, 3, 4], 3)):
        for d in docs[k:k + n]: own[f'{shape(p, d)}.' + ('png' if 'photo' in d or 'blind' in d else r.choice(['pdf', 'txt']))] = p
        k += n
    loose = r.sample(LOOSE, r.randint(1, 3))
    begun = r.choice([None, None, people[0]])   # Someone started on it already
    a, b_, c = people
    say = r.choice([
        f"The {folder} folder on my desktop is all three tenants jumbled together, {a}, {b_} and {c}. Can you give each of them their own folder in there and put their things in it? Anything that isn't about one of them can just stay where it is.",
        f"Sort out {folder} for me. One folder per tenant, named after them, everything of theirs inside. That's {a}, {b_}, {c}. Leave the general stuff loose.",
        f"So I've got this folder, {folder}, and it's got papers for {a} and {b_} and also {c}, and I can never find anything. I'd like a folder for each person inside it with their papers in. The bits that are about the building, not a person, leave those alone."])
    front = r.random() < .6
    def setup(b):
        for n in [*own, *loose]:
            if n.endswith('png'): b.image(n, 60, 40)
            elif n.endswith('pdf'): b.pdf(n, [[n[:-4]]])
            else: b.write(n, n[:-4] + '\n')
        if begun:
            f = next(x for x in own if own[x] == begun); b.rename(f, f'{begun}/{f}')
        if front: b.open()
    def check(b):
        left, seen = set(own) | set(loose), set()
        for f in b.files():
            at, _, n = f.rpartition('/')
            if not n: return f'an extra folder, {at}'
            if n not in left: return f'{f} should not be there'
            left.remove(n)
            if n in loose:
                if at: return f'{n} was moved'
            elif '/' in at or not re.search(rf"\b{own[n]}(['’]?s)?\b", at, re.I): return f'{n} is in "{at}"'
            else: seen.add((own[n], at))
        if left: return f'missing: {sorted(left)}'
        return None if len(seen) == 3 else 'more than one folder for someone'
    def solve(b):
        for f, p in own.items():
            if b.exists(f): b.rename(f, f'{p}/{f}')
    return Task(folder, say, setup, check, solve)
