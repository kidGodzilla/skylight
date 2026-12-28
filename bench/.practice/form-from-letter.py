import re
from kit import Task
CATEGORY = 'across-apps'
CLUBS = {'choir': ('Riverside Singers', 'Voice', ['Soprano', 'Alto', 'Tenor', 'Bass']), 'rowing club': ('Osier Bend Rowing', 'Level', ['Beginner', 'Improver', 'Racing']), 'pottery group': ('Kiln Street Pottery', 'Evening', ['Monday', 'Wednesday', 'Thursday'])}
def flat(s): return re.sub(r'[\W_]', '', str(s)).lower()
def make(r):
    kind = r.choice(list(CLUBS)); club, label, opts = CLUBS[kind]
    last = r.choice(['Ferreira', 'Whitlock', 'Nakamura', 'Oduya']); f1, f2 = r.sample(['Imogen', 'Marcus', 'Celeste', 'Tobias', 'Ruth'], 2)   # Two people of one family, a paper each
    def person(f):
        kin = r.choice(['Sam', 'Lydia', 'Ivor']); tel = r.sample(range(100, 999), 2)
        return dict(name=f'{f} {last}', street=f'{r.randint(2, 98)} {r.choice(["Cooper Street", "Weir Lane", "Abbey Rise"])}', town=r.choice(['Marlford', 'Easter Wick', 'Stonnery']), code=f'ZZ{r.randint(1, 9)} {r.randint(1, 9)}QX',
                    email=f'{f.lower()}.{last.lower()}@example.com', phone=f'01632 960{tel[0]}', choice=r.choice(opts), years=str(r.randint(0, 12)), kin=f'{kin} {last}', kinphone=f'01632 960{tel[1]}')
    want, twin = person(f1), person(f2)
    def pages(p, two):
        a = [f'Joining the {kind}', '', f'My name is {p["name"]}.', f'I live at {p["street"]}, {p["town"]}, {p["code"]}.', f'You can write to me at {p["email"]}', f'or ring {p["phone"]}.']
        z = [f'{label}: {p["choice"].lower() if kind == "choir" else p["choice"]}', f'I have been doing this for {p["years"]} years.' if p['years'] != '1' else 'I have been doing this for 1 year.', '', 'If anything goes wrong please ring', f'{p["kin"]} on {p["kinphone"]}.']
        return [a, z] if two else [a + [''] + z]
    two, letter = r.random() < .5, r.random() < .3     # Two pages; or the paper is a rich text letter
    ext = 'rtf' if letter else 'pdf'; mine, theirs = f'{f1} joining.{ext}', f'{f2} joining.{ext}'
    fields = [('name', 'Full name'), ('street', 'House and street'), ('town', 'Town'), ('code', 'Postcode'), ('email', 'Email'), ('phone', 'Phone'), ('choice', label), ('years', 'Years of experience'), ('kin', 'Emergency contact'), ('kinphone', "Emergency contact's phone")]
    if r.random() < .5: fields = fields[6:] + fields[:6]
    def field(i, l):
        if i == 'choice': c = f'<select id="{i}"><option value="">Choose</option>' + ''.join(f'<option>{o}</option>' for o in opts) + '</select>'
        else: c = f'<input id="{i}"' + (' type="number" min="0"' if i == 'years' else '') + '>'
        return f'<p><label><span>{l}</span> {c}</label></p>'
    css = r.choice(['label span{display:inline-block;width:240px}body{font:16px Helvetica;margin:30px}', 'label span{display:block;margin-bottom:4px}input,select{width:320px;padding:6px}body{font:16px Georgia;margin:20px 100px;background:#f2efe8}'])
    ids = ','.join(f'"{i}"' for i, _ in fields)
    html = f'<!doctype html><html lang="en"><head><title>{club}: new member</title><style>{css} input,select,button{{font:inherit}}</style></head><body><h1>{club}</h1><h2>Add a new member</h2>{"".join(field(i, l) for i, l in fields)}<p><button onclick="add()">Add member</button> <span id="said"></span></p><script>function add(){{var o={{}};[{ids}].forEach(function(i){{o[i]=document.getElementById(i).value}});save(o);document.getElementById("said").textContent="Added."}}</script></body></html>'
    folder = r.choice(['New member papers', 'Joining letters'])
    say = r.choice([f"{f1} wants to join the {kind}. Their details are in the {folder} folder on my desktop, can you copy them into this page in Safari and add them as a member?",
                    f"There's a paper from {f1} in {folder}. Fill in the new member form with what it says, all of it, and press add. Not {f2}, that one's been done.",
                    f"I hate typing these in. The new member page is open in the browser and {f1}'s letter is in the {folder} folder, put the one into the other for me and add it."])
    see = r.random() < .4
    def put(b, name, p):
        ps = pages(p, two)
        if ext == 'pdf': b.pdf(name, ps)
        else: b.rich(name, ''.join(f'<p>{l}</p>' for q in ps for l in q if l))
    def setup(b):
        put(b, mine, want); put(b, theirs, twin); b.keep['was'] = [b.digest(mine), b.digest(theirs)]
        b.page('index', html)
        if see: b.open(mine, app='Preview' if ext == 'pdf' else 'TextEdit')
        b.browse()
    def check(b):
        if [b.digest(mine), b.digest(theirs)] != b.keep['was'] or len(b.files()) != 2: return 'the papers were changed'
        got = b.saved()
        if not got: return 'nobody was added'
        if any(g != got[0] for g in got): return 'added more than one'
        bad = [k for k in want if flat(got[0].get(k, '')) != flat(want[k]) and not (k == 'street' and flat(got[0].get(k, '')) == flat(want['street'] + want['town']))]
        return f'wrong: {[(k, got[0].get(k)) for k in bad]}' if bad else None
    def solve(b): b.save(want)
    return Task(folder, say, setup, check, solve)
