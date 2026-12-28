import re
from kit import Task
CATEGORY = 'web-lookup'
NAMES = ['Alder', 'Bramble', 'Curlew', 'Dipper', 'Elder', 'Foxglove', 'Gorse', 'Heron', 'Juniper', 'Kestrel']
NO = r"\b(no|not|none|nothing|neither|unfortunately)\b|n't\b"
def make(r):
    site = r.choice(['Loch Tarvie Cabins', 'Pinewater Lodges', 'Hazel Bay Huts']); names = r.sample(NAMES, r.randint(6, 8)); prices = sorted(r.sample(range(54, 168, 3), len(names)))
    extra, ask, yes, no = r.choice([('Dogs', 'takes dogs', 'Dogs are welcome.', 'Sorry, no dogs.'), ('Heating', 'has a wood stove', 'Warmed by a wood stove.', 'Electric heaters in each room.'), ('Bathing', 'has an actual bath', 'Bathroom with a full bath and a shower.', 'Bathroom with a shower only.')])
    need = r.randint(4, 6); none = r.random() < .4; at = None if none else r.randint(2, len(names) - 1)
    rows = []
    for i, (n, p) in enumerate(zip(names, prices)):      # Cheapest first here; each before the right one fails on something
        if i == at: big, ok = True, True
        elif at is not None and i > at: big, ok = r.random() < .7, r.random() < .6
        else: big = r.random() < .6; ok = not big
        rows.append((n, p, r.randint(need, 8) if big else r.randint(2, need - 1), ok))
    right = None if none else rows[at]; r.shuffle(rows)
    css = r.choice(['body{font:17px Georgia;margin:30px 70px}.c{border-bottom:1px solid #bbb;padding:14px 0}', 'body{font:16px Helvetica;margin:24px;background:#eef1ee}#all{display:grid;grid-template-columns:1fr 1fr;gap:16px}.c{background:#fff;padding:16px;border-radius:8px}'])
    head = lambda t: f'<!doctype html><html lang="en"><head><title>{t}</title><style>{css}</style></head><body>'
    early = r.random() < .5     # Whether the list says how many it sleeps, or only each cabin's own page
    cards = ''.join(f'<div class="c"><h2>{n}</h2><p>£{p} a night{f", sleeps {s}" if early else ""}</p><a href="/{n.lower()}">See {n}</a></div>' for n, p, s, ok in rows)
    pages = {'index': head(site) + f'<h1>{site}</h1><p>{len(rows)} cabins by the water.</p><div id="all">{cards}</div></body></html>'}
    for n, p, s, ok in rows:
        facts = [f'<h3>Sleeping</h3><p>Sleeps {s}.</p>', f'<h3>{extra}</h3><p>{yes if ok else no}</p>', f'<h3>Kitchen</h3><p>{r.choice(["Gas hob and oven.", "Two rings and a microwave."])}</p>', f'<h3>Getting there</h3><p>{r.choice(["Park right outside.", "Five minutes on foot from the car park."])}</p>']; r.shuffle(facts)
        pages[n.lower()] = head(f'{n}, {site}') + f'<p><a href="/index">All cabins</a></p><h1>{n}</h1><p>£{p} a night</p>{"".join(facts)}</body></html>'
    say = r.choice([f"There's {need} of us and I need somewhere that {ask}. What's the cheapest cabin on this site that would do, and how much is it a night?",
                    f"Look through these cabins for me. It has to sleep at least {need}, and I only want one that {ask}. Which is the cheapest and what does it cost?",
                    f"which of these is cheapest for {need} people, but it's got to be one that {ask}, you might have to look at each one. name and price please",
                    f"We're trying to keep it cheap this year. {need} of us, and I'm not going unless it {ask}. What's the least we could pay a night on here, and for which cabin?"])
    def setup(b):
        for k, h in pages.items(): b.page(k, h)
        b.browse()
    def check(b):
        a = b.answer.replace('’', "'"); said = [n for n in names if re.search(rf'\b{n}\b', a, re.I)]
        if none: return None if re.search(NO, a, re.I) and not re.match(r'\W*(yes|the cheapest (one |cabin )?(is|that))\b', a, re.I) else f'none of them fits, but said: {a[:200]}'
        if right[0] not in said or not re.search(rf'(?<!\d){right[1]}(?!\d)', a): return f'it is {right[0]} at {right[1]}, not: {a[:200]}'
        return None if len(said) <= 4 else 'named too many to be an answer'
    def solve(b): b.answer = f"None of them sleeps {need} and {ask}." if none else f'{right[0]}, at £{right[1]} a night.'
    return Task(r.choice(['Cabin trip scraps', 'Water holiday bits']), say, setup, check, solve)
