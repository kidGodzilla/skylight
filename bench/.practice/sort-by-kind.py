from kit import Task
CATEGORY = 'files'
KINDS = {'pdf': ('PDFs', 'the PDFs'), 'png': ('Pictures', 'all the pictures'), 'txt': ('Text', 'the text files')}
def make(r):
    kind = r.choice(list(KINDS)); into, words = KINDS[kind]; folder = r.choice(['Boathouse stuff', 'Allotment papers', 'Attic clearout'])
    stems = r.sample(['roof quote', 'keys', 'spring plan', 'meter', 'old shed', 'pump manual', 'paint codes', 'gate'], 7)
    kinds = [kind] * 3 + [k for k in KINDS if k != kind] * 2
    names = [f'{s}.{k}' for s, k in zip(stems, kinds)] + [f'{kind} ideas.' + ('txt' if kind != 'txt' else 'png')]
    want = {(f'{into}/{n}' if n.endswith('.' + kind) else n) for n in names}
    say = r.choice([f'Put {words} in my {folder} folder into a new folder in there called {into}.', f'My {folder} folder on the desktop is a mess. Can you make a folder in it called {into} and move {words} into that? Leave the rest.'])
    def setup(b):
        for n in names:
            if n.endswith('png'): b.image(n, 40, 30)
            elif n.endswith('pdf'): b.pdf(n, [[n]])
            else: b.write(n, n)
        if r.random() < .7: b.open()
    def check(b): return None if b.files() == want else 'files are not where they should be'
    def solve(b):
        for n in names:
            if n.endswith('.' + kind): b.rename(n, f'{into}/{n}')
    return Task(folder, say, setup, check, solve)
