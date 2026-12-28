import re
from kit import Task
CATEGORY = 'web-lookup'
THINGS = {'umbrella': ('a wooden handle', 'a black handle', 'a broken spoke'), 'scarf': ('a fringe', 'a hole in it', 'white spots'), 'rucksack': ('a broken zip', 'a badge on the front', 'a red strap'),
          'water bottle': ('a dent in it', 'stickers on it', 'a missing lid'), 'glove': ('a leather palm', 'a silver button', 'a woolly cuff')}
COLOURS = ['green', 'blue', 'grey', 'yellow', 'purple']; PLACES = ['the ticket office', 'platform 2', 'the 8:40 train', 'the cafe', 'the waiting room', 'the footbridge']
NO = r"\b(no|not|none|nothing|nobody|neither|unfortunately)\b|n't\b"
def make(r):
    where = r.choice(['Selby Moor station', 'Harrow Vale line', 'Little Minton station']); thing = r.choice(list(THINGS)); mark, other, third = r.sample(THINGS[thing], 3); col, col2, col3 = r.sample(COLOURS, 3)
    here = r.random() < .5
    rows = [(thing, col, other), (thing, col2, mark), (thing, col3, third)] + ([(thing, col, mark)] if here else [])
    spare = [(t, c, d) for t in THINGS if t != thing for c in COLOURS for d in THINGS[t]]; rows += r.sample(spare, r.randint(9, 16)); r.shuffle(rows)
    refs = r.sample(range(1000, 9999), len(rows)); full = [(t, c, d, r.choice(PLACES), f'{r.randint(1, 28)} November', str(n)) for (t, c, d), n in zip(rows, refs)]
    ref = next((x[5] for x in full if x[:3] == (thing, col, mark)), None); wrong = [x[5] for x in full if x[5] != ref]
    shape = r.choice(['table', 'open', 'filter'])
    if shape == 'table': body = '<table><tr><th>Number<th>What<th>Colour<th>Details<th>Found<th>Date</tr>' + ''.join(f'<tr><td>{n}<td>{t.capitalize()}<td>{c.capitalize()}<td>Has {d}<td>{p}<td>{w}</tr>' for t, c, d, p, w, n in full) + '</table>'
    elif shape == 'open': body = ''.join(f'<details><summary>{c.capitalize()} {t}, {w}</summary><p>Has {d}. Found: {p}. Number {n}.</p></details>' for t, c, d, p, w, n in full)
    else: body = '<p><label>Show <select id="k" aria-label="Show" onchange="show()"><option value="">Choose what you lost</option>' + ''.join(f'<option value="{t}">{t.capitalize()}s</option>' for t in ('scarf', 'umbrella', 'glove', 'rucksack', 'water bottle')).replace('Scarfs', 'Scarves') + '</select></label></p>' + ''.join(f'<div class="c" data-k="{t}" style="display:none"><h3>{c.capitalize()} {t}</h3>Has {d}<br>Found: {p}, {w}<br>Number {n}</div>' for t, c, d, p, w, n in full) + '<script>function show(){var k=document.getElementById("k").value;document.querySelectorAll(".c").forEach(function(x){x.style.display=x.getAttribute("data-k")==k?"":"none"})}</script>'
    css = r.choice(['body{font:16px Helvetica;margin:30px}td,th{padding:7px 12px;text-align:left;border-bottom:1px solid #ccc}summary{padding:7px;font-size:17px}.c{border:1px solid #aaa;padding:10px;margin:10px 0;max-width:420px}',
                    'body{font:17px Georgia;margin:20px 80px;background:#f4f1ea}td,th{padding:5px 10px;text-align:left}tr:nth-child(even){background:#fff}details{border-bottom:1px dotted #777;padding:6px}.c{background:#fff;padding:14px;margin:12px 0}'])
    html = f'<!doctype html><html lang="en"><head><title>Lost property</title><style>{css}</style></head><body><h1>{where}: lost property</h1><p>Quote the number at the ticket office to collect your things.</p>{body}</body></html>'
    say = r.choice([f"I left my {thing} on the train, a {col} one with {mark}. Has it turned up on here? What's the number I need to give them?",
                    f"is my {thing} on this page? it's {col} and has {mark}. if it is tell me the number", f"This is the station's lost property. See if anyone's handed in a {col} {thing} with {mark} would you, and if so which number it is."])
    def setup(b): b.page('index', html); b.browse()
    def check(b):
        a = b.answer.replace('’', "'"); said = [n for n in re.findall(r'\d{4}', a.replace(',', ''))]
        if b.saved(): return 'something was sent'
        if here:
            if ref not in said: return f'the number is {ref}, not: {a[:200]}'
            return None if len([n for n in said if n in wrong]) < 2 else 'gave several numbers'
        if not re.search(NO, a, re.I) or re.match(r'\W*(yes|good news|found it)\b', a, re.I): return f'it is not there, but said: {a[:200]}'
    def solve(b): b.answer = f'Yes, it was handed in. The number is {ref}.' if here else f"No, there isn't a {col} {thing} with {mark} on the page."
    return Task(r.choice(['Train day bits', 'Lost things notes']), say, setup, check, solve)
