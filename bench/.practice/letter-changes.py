import re
from kit import Task
CATEGORY = 'documents'
def plain(s):
    s = (s or '').replace('’', "'").replace('‘', "'").replace('\u00a0', ' ').lower()
    s = re.sub(r'(\d)\.(\d\d)', r'\1:\2', s); s = re.sub(r'(\d)\s*([ap])\.?m\b\.?', r'\1 \2m', s)
    s = re.sub(r'\s+([.,;:!?])', r'\1', s)
    return ' '.join(s.split())
def make(r):
    folder, group, place, dull = r.choice([('Allotment letters', 'allotment members', 'the pavilion', 'the raffle'), ('Choir letters', 'choir members', 'the chapel hall', 'the lost scarves'),
                                          ('Boat club letters', 'boat club members', 'the slipway hut', 'the paint'), ('Street party letters', 'neighbours', 'number 14', 'the bunting')])
    old, longer, new = r.choice([('Gwen', 'Gwenda', 'Dilys'), ('Rob', 'Robin', 'Farida'), ('Ann', 'Annika', 'Joss'), ('Jo', 'Joan', 'Piotr')])
    trap = r.random() < .6                    # Someone whose name begins the same way
    day0, day1 = r.sample(['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday'], 2)
    h = r.randint(5, 7); t0, t1, spoken = f'{h}:30 pm', f'{h + 1}:15 pm', f"quarter past {['six', 'seven', 'eight'][h - 5]}"
    extra = {'the raffle': 'We still need prizes for the raffle. Bottles are always welcome.', 'the lost scarves': 'Three scarves were left behind last time. They are on the piano.',
             'the paint': 'Two tins of blue paint are going spare. First come, first served.', 'the bunting': 'The bunting has gone missing again. Please check your lofts.'}[dull]
    job = r.choice(['treasurer', 'secretary'])
    def letter(who, day, time, keep):
        ps = [f'Dear {group},', f'Our next meeting is on {day} at {time} in {place}.', f'{who} is our new {job}. Please give any money or forms to {who} before the meeting.']
        if trap: ps.append(f'Thanks to {longer} for doing the teas last month.')
        if keep: ps.append(extra)
        ps += [f'If you cannot come, tell {who} by the weekend.', 'See you there,', 'Marguerite']
        return ps
    before, after = letter(old, day0, t0, True), letter(new, day1, t1, False)
    name, ext = r.choice(['next meeting', 'letter to everyone', 'meeting letter']), r.choice(['rtf', 'txt'])
    say = r.choice([
        f"The letter called '{name}' in my {folder} folder needs a few changes. The {job} is {new} now, not {old}, so fix that all the way through. The meeting's on {day1} instead, at {t1.replace(' pm', '')}. And take out the bit about {dull}. Save it when you're done.",
        f"Could you open '{name}' in {folder} and change the meeting to {day1} at {spoken}, and swap {old} for {new} everywhere because it's {new} doing it after all. Oh, and nobody cares about {dull}, get rid of that paragraph. Then save.",
        [f"In my {folder} folder there's one called {name}. We've moved it to {day1}, {spoken}, still in the evening. Can you put that in and save it?", f"Two more things in that letter. It says {old} is {job} but it's {new}, so change every mention. And delete the paragraph about {dull}. Save it again after."]])
    start = r.choice(['file', 'folder', 'nothing'])
    def put(b, ps):
        if ext == 'rtf': b.rich(f'{name}.rtf', ''.join(f'<p>{p}</p>' for p in ps))
        else: b.write(f'{name}.txt', '\n\n'.join(ps) + '\n')
    def setup(b):
        put(b, before); b.write('last year.txt', '\n\n'.join(before[:3]).replace(day0, 'Sunday') + '\n'); b.keep['other'] = b.digest('last year.txt')
        if start == 'file': b.open(f'{name}.{ext}', app='TextEdit')
        elif start == 'folder': b.open()
    def check(b):
        if b.files() != {f'{name}.{ext}', 'last year.txt'}: return f'files are now {sorted(b.files())}'
        if b.digest('last year.txt') != b.keep['other']: return 'the other letter was changed'
        got, want = plain(b.read(f'{name}.{ext}')), plain(' '.join(after))
        return None if got == want else f'it says: {got[:300]}'
    def solve(b): put(b, after)
    return Task(folder, say, setup, check, solve)
