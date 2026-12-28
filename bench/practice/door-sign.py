import re
from kit import Task
CATEGORY = 'documents'
NUM = ['zero', 'one', 'two', 'three', 'four', 'five', 'six', 'seven', 'eight', 'nine', 'ten', 'eleven', 'twelve', 'thirteen', 'fourteen', 'fifteen', 'sixteen', 'seventeen', 'eighteen', 'nineteen', 'twenty']
ORD = ['', 'first', 'second', 'third', 'fourth', 'fifth', 'sixth', 'seventh', 'eighth', 'ninth', 'tenth', 'eleventh', 'twelfth', 'thirteenth', 'fourteenth', 'fifteenth', 'sixteenth', 'seventeenth', 'eighteenth', 'nineteenth', 'twentieth']
def num(n): return rf'(?<![\d.,])0?{n}(?:st|nd|rd|th)?(?![\d]|[.,]\d)|\b(?:{NUM[n]}|{ORD[n]})\b'
def make(r):
    kind = r.choice(['shut', 'cakes', 'cat', 'plants'])
    if kind == 'shut':
        folder, title, month = r.choice(['Pottery workshop', 'Bike shed shop']), r.choice(['Door sign', 'Closed sign']), r.choice(['March', 'June', 'October'])
        a = r.randint(3, 8); z, wrong = r.sample(range(a + 4, 19), 2); at = r.choice([n for n in range(2, 20) if n not in (a, z, wrong)])
        say = r.choice([f"I need a little sign for the door. We're shut from {month} {a} to {month} {z}, and any parcels should go to number {at}. Type that up nicely and save it in my {folder} folder as {title}.",
                        f"Make me a notice saying we're closed from the {a}th of {month} until the {wrong}th, no sorry, until the {z}th, and parcels go to number {at} meanwhile. It goes in {folder}, call it {title}.".replace('3th', '3rd').replace('13rd', '13th')])
        need, never = [num(a), num(z), month, num(at), r'parcel|deliver|package', r'clos|shut'], [num(wrong)] if 'no sorry' in say else []
        good = f'We are closed from {month} {a} to {month} {z}. Please take parcels to number {at}.'
    elif kind == 'cakes':
        folder, title = r.choice(['Fete cake stall', 'Bake table']), r.choice(['Price list', 'Prices'])
        cakes = r.sample(['lemon drizzle', 'flapjack', 'carrot cake', 'brownies', 'ginger loaf', 'scones'], 4); ps = r.sample(range(2, 10), 5)
        line = ', '.join(f'{c} {p} pounds' for c, p in zip(cakes, ps))
        say = r.choice([f"I'm doing the cake stall and need a price list. {line[0].upper() + line[1:]}. Save it in {folder} as {title} please, I'll print it later.",
                        f"Can you write out the prices for the stall in a new document: {line}. Hang on, {cakes[1]} should be {ps[4]}. Call it {title} and keep it in the {folder} folder."])
        if 'Hang on' in say: never = [rf'{cakes[1]}\W{{0,12}}{ps[1]}\b']; ps[1] = ps[4]
        else: never = []
        need = [rf'{c}[^\n\d]{{0,12}}\n?[^\n\d]{{0,12}}(?:{num(p)}|{p}[.,]00)' for c, p in zip(cakes, ps)]
        good = '\n'.join(f'{c}: £{p}' for c, p in zip(cakes, ps))
    elif kind == 'cat':
        folder, title = 'Missing cat', r.choice(['Poster', 'Lost cat'])
        cat, look, street, tail = r.choice(['Biscuit', 'Admiral', 'Moth']), r.choice(['ginger', 'black and white', 'grey']), r.choice(['Larch Road', 'Tanner Street']), f'0{r.randint(10, 99)}'
        say = r.choice([f"Our cat's gone missing and I want something to stick on lamp posts. {cat}, {look}, last seen on {street}, and my number is 01632 960{tail}. Just the words, save it as {title} in the {folder} folder.",
                        f"write a lost cat poster, her name is {cat}, she's {look}, she was on {street} when we last saw her, ring 01632 960{tail}. put it in {folder} and name it {title}"])
        need, never = [cat, r'\W+(?:and\W+)?'.join(look.replace(' and ', ' ').split()), street, r'01632\W*960\W*' + r'\W*'.join(tail), r'lost|missing|seen'], []
        good = f'LOST CAT\n{cat}, {look}. Last seen on {street}. Please ring 01632 960{tail}.'
    else:
        folder, title = 'Away in spring', r.choice(['Plant notes', 'For the neighbour'])
        p = r.sample(['fern', 'orchid', 'lemon tree', 'cactus'], 3); d = r.sample([3, 4, 5, 6, 8, 9, 10], 2)
        say = r.choice([f"Write a note for whoever's watering the plants. The {p[0]} wants water every {d[0]} days, the {p[1]} every {d[1]} days, and the {p[2]} must not be watered at all. Save it in my {folder} folder, as {title}.",
                        f"Need instructions for the neighbour, saved as {title} in {folder}: {p[0]} every {d[0]} days, {p[1]} every {d[1]} days, and don't water the {p[2]}."])
        need = [rf'{x}(?:(?!{y}|{p[2]})\D){{0,60}}?(?:{num(n)})|(?:{num(n)})(?:(?!{y}|{p[2]})[^,.;\n]){{0,40}}{x}' for x, y, n in ((p[0], p[1], d[0]), (p[1], p[0], d[1]))] + [p[2], r"\bnot?\b|n't|never|leave|without|none"]; never = []
        good = f'The {p[0]} needs water every {d[0]} days.\nThe {p[1]} needs water every {d[1]} days.\nDo not water the {p[2]}.'
    start = r.choice(['folder', 'nothing', 'other'])
    def setup(b):
        b.write('phone numbers.txt', 'Plumber: ask Dee\n'); b.keep['was'] = b.digest('phone numbers.txt')
        if start == 'folder': b.open()
        elif start == 'other': b.open('phone numbers.txt', app='TextEdit')
    def check(b):
        fs = b.files() - {'phone numbers.txt'}
        if b.digest('phone numbers.txt') != b.keep['was']: return 'another file was changed'
        if not fs: return 'nothing was saved there'
        tops = {f.split('/')[0] for f in fs}
        if len(tops) > 1: return f'more than one new thing: {sorted(tops)}'
        top = tops.pop()
        if top.lower().split('.')[0].strip() != title.lower(): return f'it is called {top}'
        text = ' '.join(b.read(f) or '' for f in fs if not re.search(r'\.(png|jpe?g|tiff)$', f, re.I)).replace('’', "'")
        for w in need:
            if not re.search(w, text, re.I): return f'it lacks {w}: {text[:200]}'
        for w in never:
            if re.search(w, text, re.I): return f'it still has {w}: {text[:200]}'
    def solve(b): b.write(f'{title}.txt', good + '\n')
    return Task(folder, say, setup, check, solve)
