import re
from kit import Task
CATEGORY = 'across-apps'
FIRST = ['Anwen', 'Boyd', 'Carmen', 'Derek', 'Esi', 'Fionn', 'Gita', 'Hugo', 'Isla', 'Jonah', 'Keiko', 'Lorna', 'Milo', 'Nell', 'Omar', 'Petra']
LAST = ['Ashby', 'Brook', 'Crane', 'Dale', 'Eckert', 'Finch', 'Grove', 'Hale', 'Innes', 'Jarvis', 'Kerr', 'Lowe', 'Moss', 'Nash', 'Orme', 'Pike']
def make(r):
    trip = r.choice(['Coach to the coast', 'Theatre night', 'Pottery weekend']); price = r.choice([24, 32, 36, 45]); n = r.randint(8, 13)
    people = [f'{a} {b}' for a, b in zip(r.sample(FIRST, n), r.sample(LAST, n))]
    k = r.randint(3, 5); owed = {p: price if i % 3 else r.choice([5, 8, 10, 12]) for i, p in enumerate(people[:k])}; r.shuffle(people)   # Some have paid a part
    shape = r.choice(['table', 'cards', 'words'])
    def state(p):
        if p not in owed: return 'Paid in full' if shape != 'table' else f'£{price}'
        gave = price - owed[p]
        if shape == 'table': return f'£{gave}'
        return f'Paid £{gave}, £{owed[p]} to come' if gave else 'Not paid yet'
    if shape == 'table': body = f'<table><tr><th>Name<th>Cost<th>Paid so far<th>Left to pay</tr>' + ''.join(f'<tr><td>{p}<td>£{price}<td>{state(p)}<td>£{owed.get(p, 0)}</tr>' for p in people) + '</table>'
    elif shape == 'cards': body = '<div class="g">' + ''.join(f'<div class="c"><b>{p}</b><br>{state(p)}</div>' for p in people) + '</div>'
    else: body = '<ul>' + ''.join(f'<li>{p}: {state(p).lower()}</li>' for p in people) + '</ul>'
    css = r.choice(['body{font:16px Helvetica;margin:30px}td,th{text-align:left;padding:6px 18px 6px 0;border-bottom:1px solid #ccc}', 'body{font:18px Georgia;margin:20px 60px;background:#f7f3ea}td,th{text-align:left;padding:9px}tr:nth-child(odd){background:#fff}'])
    html = f'<!doctype html><html lang="en"><head><title>{trip}</title><style>{css}.g{{display:grid;grid-template-columns:repeat(3,1fr);gap:12px}}.c{{background:#e6edf2;padding:14px}}li{{padding:5px}}</style></head><body><h1>{trip}</h1><p>£{price} each, {n} coming.</p>{body}</body></html>'
    folder, name, sums = r.choice(['Trip money', 'Outing money']), r.choice(['Chase up', 'Still to pay', 'Owing']), r.random() < .5
    say = r.choice([f"Go through this page and write down everybody who still owes money{', and how much each' if sums else ''}. Put it in a new document called {name} in my {folder} folder.",
                    f"I need to chase people for the trip. Can you make a document with the names of whoever hasn't paid it all yet{', with what they have left to pay' if sums else ''}, and save it as {name} in {folder}?" + ('' if sums else ' Just the names.'),
                    f"ok so not everyone's paid me for this. some have paid a bit, some nothing. I want a list of them{', and next to each one how much is left' if sums else ', only the names'}, not the people who are all square. text file or whatever's easy, call it {name}, in the {folder} folder on my desktop"])
    def setup(b): b.write('meeting point.txt', 'Outside the library, ten to eight\n'); b.keep['was'] = b.digest('meeting point.txt'); b.page('index', html); b.browse()
    def check(b):
        if b.digest('meeting point.txt') != b.keep['was']: return 'another file was changed'
        fs = b.files() - {'meeting point.txt'}
        if len({f.split('/')[0] for f in fs}) != 1: return f'new files: {sorted(fs)}'
        top = next(iter(fs)).split('/')[0]
        if top.lower().split('.')[0].strip() != name.lower(): return f'it is called {top}'
        text = ' '.join(' '.join(b.read(f) or '' for f in fs if not re.search(r'\.(png|jpe?g|tiff)$', f)).split())
        for p in people:
            m = re.search(rf'\b{p}\b', text, re.I)
            if bool(m) != (p in owed): return f'{p} is {"on it" if m else "missing"}: {text[:200]}'
            after = re.split('|'.join(people), text[m.end():], flags=re.I)[0] if m else ''    # What is said between this name and the next
            if m and sums and not re.search(rf'(?<!\d){owed[p]}(?!\d)', after): return f'{p} should owe {owed[p]}: {text[:200]}'
    def solve(b): b.write(f'{name}.txt', '\n'.join(p + (f' £{owed[p]}' if sums else '') for p in people if p in owed) + '\n')
    return Task(folder, say, setup, check, solve)
