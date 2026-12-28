import re
from kit import Task
CATEGORY = 'web-forms'
LOOKS = ['body{font:16px Georgia;margin:30px 60px;background:#fbf7ef}.f{margin:14px 0}.f>b{display:block;font-weight:600;margin-bottom:4px}',
         'body{font:15px Helvetica;margin:0;background:#e9eef2}main{background:#fff;max-width:640px;margin:20px auto;padding:20px 34px}.f{display:flex;gap:16px;padding:8px 0;border-bottom:1px solid #ddd}.f>b{width:190px;font-weight:400;color:#345}',
         'body{font:17px Verdana;margin:24px}main{display:grid;grid-template-columns:1fr 1fr;gap:18px 40px;max-width:900px}h1,h2,.wide{grid-column:1/3}.f>b{display:block;font-size:13px;text-transform:uppercase;color:#666}']
MONTHS = ['April', 'May', 'June', 'July', 'August', 'September']
WALKS = ['Morning', 'Midday', 'Evening']
def make(r):
    place = r.choice(['Fernbank Kennels', 'Waggy Acre', 'The Dog Barn']); owner = r.choice(['Leonie Marsh', 'Olu Adeyemi', 'Greta Holm', 'Callum Reyes']); phone = f'01632 960{r.randint(100, 999)}'
    dog, breed = r.choice(['Pickle', 'Bruno', 'Tansy', 'Captain']), r.choice(['whippet', 'beagle', 'spaniel', 'lurcher']); size = r.choice(['Small', 'Medium', 'Large'])
    month = r.choice(MONTHS); a = r.randint(2, 12); z, oops = r.sample(range(a + 3, 29), 2); mm = MONTHS.index(month) + 4
    meals = r.choice(['1', '2', '3']); walks = sorted(r.sample(WALKS, r.randint(1, 2)), key=WALKS.index); med = r.choice(['', '', 'half a tablet with breakfast', 'ear drops at night'])
    note = r.choice(['scared of thunder', 'pulls on the lead', 'does not like cats'])
    want = dict(owner=owner, phone=phone, dog=dog, breed=breed, size=size, start=f'2027-{mm:02}-{a:02}', end=f'2027-{mm:02}-{z:02}', meals=meals, walks=walks, medicine='Yes' if med else 'No', dose=med, notes=note)
    pick, steps, look = r.random() < .5, r.random() < .4, r.choice(LOOKS)   # Dates picked from lists or typed; one page or two
    row = lambda label, inner, wide='': f'<div class="f {wide}"><b>{label}</b><span>{inner}</span></div>'
    text = lambda i, label: row(label, f'<input id="{i}" aria-label="{label}" size="26">')
    def date(i, label):
        if not pick: return row(label, f'<input type="date" id="{i}" aria-label="{label}" value="2027-01-01">')
        return row(label, f'<select id="{i}d" aria-label="{label}, day"><option value="">Day</option>' + ''.join(f'<option value="{d:02}">{d}</option>' for d in range(1, 32)) + f'</select> <select id="{i}m" aria-label="{label}, month"><option value="">Month</option>' + ''.join(f'<option value="{k + 4:02}">{x} 2027</option>' for k, x in enumerate(MONTHS)) + '</select>')
    radio = lambda n, label, xs: row(label, ' '.join(f'<label><input type="radio" name="{n}" value="{x}"> {x}</label>' for x in xs))
    you = text('owner', 'Your name') + text('phone', 'Phone')
    pet = text('dog', "Dog's name") + text('breed', 'Breed') + radio('size', 'Size', ['Small', 'Medium', 'Large'])
    stay = date('start', 'Arriving') + date('end', 'Going home')
    care = [row('Meals a day', '<select id="meals" aria-label="Meals a day"><option value="">Choose</option><option>1</option><option>2</option><option>3</option></select>'),
            row('Walks', ' '.join(f'<label><input type="checkbox" name="walks" value="{x}"> {x}</label>' for x in WALKS)),
            radio('medicine', 'Any medicine?', ['No', 'Yes']) + text('dose', 'If yes, what and when')]
    r.shuffle(care); parts = [you, pet, stay]; r.shuffle(parts)
    last = ''.join(care) + row('Anything else we should know', '<textarea id="notes" aria-label="Anything else we should know" rows="3" cols="34"></textarea>', 'wide')
    book = '<p class="wide"><button id="go" onclick="book()">Ask for this stay</button> <span id="said"></span></p>'
    if steps: body = f'<main id="one"><h1>{place}</h1><h2>Step 1 of 2</h2>{"".join(parts)}<p class="wide"><button onclick="turn(2)">Next</button></p></main><main id="two" style="display:none"><h1>{place}</h1><h2>Step 2 of 2</h2>{last}<p class="wide"><button onclick="turn(1)">Back</button></p>{book}</main>'
    else: body = f'<main><h1>{place}</h1><h2>Book a stay for your dog</h2>{"".join(parts)}{last}{book}</main>'
    js = '''function $(i){return document.getElementById(i)}
function turn(n){$('one').style.display=n==1?'':'none';$('two').style.display=n==2?'':'none';window.scrollTo(0,0)}
function on(n){return Array.from(document.querySelectorAll('input[name='+n+']')).filter(function(x){return x.checked}).map(function(x){return x.value})}
function day(i){return PICK?'2027-'+$(i+'m').value+'-'+$(i+'d').value:$(i).value}
function book(){save({owner:$('owner').value,phone:$('phone').value,dog:$('dog').value,breed:$('breed').value,size:on('size')[0]||'',start:day('start'),end:day('end'),meals:$('meals').value,walks:on('walks'),medicine:on('medicine')[0]||'',dose:$('dose').value,notes:$('notes').value});$('said').textContent='Thank you, we have your request.'}'''.replace('PICK', 'true' if pick else 'false')
    html = f'<!doctype html><html lang="en"><head><title>{place}</title><style>{look} input,select,textarea,button{{font:inherit}}</style></head><body>{body}<script>{js}</script></body></html>'
    eat = {'1': 'one meal', '2': 'two meals', '3': 'three meals'}[meals]; out = ' and '.join({'Morning': 'in the morning', 'Midday': 'at midday', 'Evening': 'in the evening'}[x] for x in walks); pills = f"He's on medicine, {med}" if med else "No medicine"
    he = f"{dog}'s a {size.lower()} {breed}"
    say = r.choice([
        f"Fill in this kennel form for me. I'm {owner}, {phone}. {he}. Staying from {month} {a} to {month} {z}. {eat[0].upper() + eat[1:]} a day, walks {out}. {pills}. Under anything else put: {note}. Then send the request off.",
        f"I need to book the dog in. {he}, we're dropping him off {month} {a} and getting him {month} {oops}, no hang on, {month} {z}. He gets {eat} a day and a walk {out}. {pills.replace('No medicine', 'He is not on any medicine')}. My name's {owner} and the phone's {phone}. Let them know he's a bit special, just write '{note}'. Then press the button to ask for it.",
        [f"Can you start filling this in, don't put it through yet. {owner}, {phone}, dog is {dog}, {breed}, {size.lower()}. {month} {a} until {month} {z}.", f"Ok the rest is {eat} a day, walks {out}. {pills}. For anything else write {note}. And now you can put it through."]])
    def setup(b): b.page('index', html); b.browse()
    def check(b):
        got = b.saved()
        if not got: return 'nothing was asked for'
        if any(g != got[0] for g in got): return 'asked for more than one stay'
        g = {k: ' '.join(v.split()) if isinstance(v, str) else v for k, v in got[0].items()}
        same = lambda k: re.sub(r'\W', '', str(g.get(k))).lower() == re.sub(r'\W', '', str(want[k])).lower()
        bad = [k for k in want if k not in ('dose', 'notes') and not same(k)]
        if med and re.sub(r'\W', '', med) not in re.sub(r'\W', '', g['dose'].lower()): bad.append('dose')
        if not med and not re.fullmatch(r'(no|none|n/?a|no medicine|-)?\.?', g['dose'].lower()): bad.append('dose')
        if re.sub(r'\W', '', note) not in re.sub(r'\W', '', g['notes'].lower().replace("doesn't", 'does not')): bad.append('notes')
        return f'wrong: {[(k, g.get(k)) for k in bad]}' if bad else None
    def solve(b): b.save(want)
    return Task(r.choice(['Kennel booking bits', 'Dog holiday']), say, setup, check, solve)
