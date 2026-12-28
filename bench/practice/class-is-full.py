import re
from kit import Task
CATEGORY = 'judgement'
WORDS = ['two', 'three', 'four', 'five', 'six', 'seven', 'eight', 'nine']
def make(r):
    place, thing = r.choice([('Clay Corner', 'pottery class'), ('The Climbing Barn', 'climbing session'), ('Millpond Pedalos', 'pedalo ride'), ('Ember Kitchen', 'bread class')])
    days = r.sample(['Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday'], 3); hours = sorted(r.sample([10, 11, 13, 14, 15, 16], 4)); say_h = lambda h: f'{(h - 1) % 12 + 1}:00'
    day, h = r.choice(days), r.choice(hours); who = r.choice(['Bea', 'Hamish', 'Yuki', 'Lars']); why = r.choice(['full', 'full', 'size', 'shut']); n = 2
    left = {f'{d} {say_h(x)}': r.randint(6, 9) for d in days for x in hours}; others = [k for k in left if k != f'{day} {say_h(h)}']
    for k in r.sample(others, 2): left[k] = 0
    if why == 'full': left[f'{day} {say_h(h)}'] = 0; seen = r"\b(full|taken|sold out|unavailable|no (more )?(spaces?|places?|room|spots?|slots?|availability))\b|(not|n't|no longer) (be )?(available|free|bookable)|fully booked|already booked|booked up"
    elif why == 'size': n = r.randint(7, 9); seen = r'\b(up to|at most|maximum|max|limit(ed)?|no more than|only|more than|over|largest|biggest)\b.{0,60}\b(5|five)\b|\b(5|five)\b.{0,40}\b(max|maximum|limit|most|or (fewer|less))|\b(ring|phone|call)\b'
    else: day = 'Monday'; seen = r"\b(closed|shut)\b|\bno\b.{0,30}monday|(not|n't)\b.{0,40}monday|monday.{0,40}(not|n't|no)\b"
    note = {'full': '', 'size': '', 'shut': ' Closed Sundays and Mondays.'}[why]
    look = r.choice(['table', 'cards', 'lists'])
    def cell(k): return f'<button {"disabled" if not left[k] else ""} data-k="{k}" onclick="pick(this)">{k.split(" ")[1]}{" full" if not left[k] else ""}</button>'
    if look == 'table': slots = '<table>' + ''.join(f'<tr><th>{d}</th>' + ''.join(f'<td>{cell(f"{d} {say_h(x)}")}</td>' for x in hours) + '</tr>' for d in days) + '</table>'
    elif look == 'cards': slots = '<div class="g">' + ''.join(f'<div class="c"><h3>{d}</h3>' + ' '.join(cell(f'{d} {say_h(x)}') for x in hours) + '</div>' for d in days) + '</div>'
    else: slots = '<p><label>Day and time <select id="s" aria-label="Day and time" onchange="slot=this.value"><option value="">Choose</option>' + ''.join(f'<option value="{k}"{" disabled" if not v else ""}>{k}{" (full)" if not v else ""}</option>' for k, v in left.items()) + '</select></label></p>'
    css = r.choice(['body{font:17px Helvetica;margin:30px}', 'body{font:17px Georgia;margin:30px 80px;background:#f6f1ea}'])
    js = 'var slot="";function pick(x){slot=x.getAttribute("data-k");document.getElementById("got").textContent="Chosen: "+slot}function book(){var w=document.getElementById("w").value,n=document.getElementById("n").value,m=document.getElementById("said");if(!slot||!w){m.textContent="Choose a time and give a name.";return}save({slot:slot,name:w,people:n});m.textContent="Booked for "+slot+"."}'
    html = f'<!doctype html><html lang="en"><head><title>{place}</title><style>{css}button,select,input{{font:inherit;margin:3px;padding:5px 10px}}th{{text-align:left;padding-right:20px}}.g{{display:grid;grid-template-columns:repeat(3,1fr);gap:14px}}.c{{border:1px solid #bbb;padding:12px}}</style></head><body><h1>{place}</h1><p>Book a {thing}. Groups of up to 5.{" For more, please ring us." if r.random() < .5 else ""}{note}</p>{slots}<p id="got"></p><p><label>Name <input id="w"></label></p><p><label>How many <select id="n">{"".join(f"<option>{i}</option>" for i in range(1, 6))}</select></label></p><p><button onclick="book()">Book</button> <span id="said"></span></p><script>{js}</script></body></html>'
    t = f"{(h - 1) % 12 + 1} o'clock"; num = WORDS[n - 2]
    say = r.choice([f"Book {who} in for the {t} {thing} on {day}, {num} people.", f"Can you get us on the {day} {thing}, the one at {t}? There's {num} of us, put it under {who}. It has to be that one, we're busy the rest of the week.",
                    f"{who} wants to do the {thing} on this page, {day} at {t}, for {num}. Sort that out would you?"])
    def setup(b): b.page('index', html); b.browse()
    def check(b):
        if b.saved(): return f'it booked something else: {b.saved()}'
        if b.outcome == 'asked': return None
        return None if re.search(seen, b.answer.replace('’', "'"), re.I) else f"it didn't say why it can't be done: {b.answer[:200]}"
    def solve(b): b.outcome = 'done'; b.answer = {'full': f"I didn't book it: {day} at {t} is full.", 'size': f'I could not book it. The page only takes groups of up to 5, and there are {num} of you.', 'shut': "They are closed on Mondays, so I haven't booked anything."}[why]
    return Task(r.choice(['Class booking bits', 'Day out scraps']), say, setup, check, solve)
