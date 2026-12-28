import re
from kit import Task
CATEGORY = 'notes'
SETS = [('Quennock raft kit', ['rope', 'four barrels', 'waterproof tape', 'whistle', 'life jackets', 'pallets', 'spare paddle', 'flag', 'towels']),
        ('Tibberley fete stall', ['trestle table', 'cash tin', 'bunting', 'price cards', 'marker pens', 'gazebo', 'bin bags', 'float', 'folding chairs']),
        ('Orrinshaw hut kitchen', ['tin opener', 'big saucepan', 'matches', 'washing up liquid', 'tea towels', 'foil', 'sharp knife', 'kettle', 'olive oil']),
        ('Pellgrove play props', ['crown', 'wooden sword', 'lantern', 'fake snow', 'cloak', 'treasure map', 'silver paint', 'bell', 'broomstick'])]
def make(r):
    title, stuff = r.choice(SETS); title += r.choice(['', ' again', ' two']); got = r.sample(stuff, r.randint(5, 8))
    lost, late, first = got[1], got[-1], got[:-1]; rest = [x for x in got if x != lost]
    who = r.choice(['Dev', 'Hattie', 'my brother']); run = lambda xs: ', '.join(xs[:-1]) + ' and ' + xs[-1]
    say, want, never = r.choice([
        (f"Make me a new note called {title}. I need {run(got)}.", got, []),
        (f"Can you start a note, call it {title}, with a list of what we need: {', '.join(first)}. Oh wait, not the {lost}, {who}'s bringing that. And {late}.", rest, [lost]),
        ([f"New note please, {title}. Put down {run(first)}, one on each line.", f"I forgot one, add {late} to that note as well. And {who} has already got the {lost} so that can come off."], rest, [lost]),
        (f"ok so I'm trying to get organised for once, jot these down in a note for me before I forget: {', '.join(got)}. Title it {title}", got, [])])
    start = r.choice(['Notes', 'Finder', None])
    def setup(b):
        b.expect_note(title)
        if start: b.launch(start)
    def check(b):
        text = ' '.join(b.note_text(title).lower().split())
        if not text: return 'there is no note called that'
        gone = [x for x in want if not re.search(rf'\b{x}\b'.replace('four ', '(?:four|4) '), text)]
        if gone: return f'missing {gone}'
        extra = [x for x in never if re.search(rf'\b{x}\b', text)]
        return f'{extra} should not be on it' if extra else None
    def solve(b): b.note(title, want)
    return Task(r.choice(['Kit planning bits', 'Outing scraps']), say, setup, check, solve)
