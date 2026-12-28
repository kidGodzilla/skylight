import json
from kit import Task
CATEGORY = 'web-forms'
LOOKS = ['body{font:16px Helvetica;margin:30px;max-width:720px}.i{display:flex;gap:14px;align-items:center;padding:9px 0;border-bottom:1px solid #ccc}.i b{flex:1;font-weight:400}',
         'body{font:16px Georgia;margin:20px;background:#eef4ea}#list{display:grid;grid-template-columns:repeat(3,1fr);gap:14px}.i{background:#fff;border-radius:10px;padding:14px}.i b{display:block;margin-bottom:8px}',
         'body{font:18px Trebuchet MS;margin:0 0 0 200px;background:linear-gradient(90deg,#254d32 180px,#fff 0)}.i{padding:10px;max-width:520px}.i:nth-child(odd){background:#f3f3f3}.i b{display:inline-block;width:220px}']
STOCK = ['onions', 'red onions', 'carrots', 'potatoes', 'sweet potatoes', 'leeks', 'beetroot', 'mushrooms', 'spring greens', 'tomatoes', 'cherry tomatoes', 'eggs', 'apples', 'pears']
def make(r):
    farm = r.choice(['Hollowfield Farm', 'Nettlecombe Veg', 'Two Acre Growers']); all_ = r.sample(STOCK, len(STOCK)); n = r.randint(5, 7)
    if r.random() < .6:      # Two that sound alike, both in the box
        x, y = r.choice([('onions', 'red onions'), ('potatoes', 'sweet potatoes'), ('tomatoes', 'cherry tomatoes')]); all_ = [x, y] + [s for s in all_ if s not in (x, y)]
    box = {s: r.randint(1, 4) for s in all_[:n]}; up, off = all_[0], all_[2]; add = r.choice([s for s in all_[n:] if s in ('leeks', 'eggs', 'apples', 'pears', 'mushrooms', 'beetroot', 'carrots', 'spring greens')])
    to, more = box[up] + r.randint(2, 3), r.randint(1, 3); day0, day1, day2 = r.sample(['Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday'], 3)
    names = list(box); r.shuffle(names); box = {s: box[s] for s in names}
    ctl = r.choice(['step', 'number', 'select']); some = lambda k: f'{k} lot' + ('s' if k > 1 else '')
    want = {'box': {**{k: v for k, v in box.items() if k != off}, up: to, add: more}, 'day': day1}
    js = '''var box=BOX,STOCK=ALL;function $(i){return document.getElementById(i)}
function put(s,n){n=Math.max(0,Math.min(12,parseInt(n)||0));if(n)box[s]=n;else delete box[s];draw()}
function ctl(s,i){var n=box[s];
if(HOW=='step')return '<button aria-label="One less '+s+'" onclick="put(names[i],box[names[i]]-1)">-</button> <span>'.replace(/\\[i\\]/g,'['+i+']')+n+'</span> <button aria-label="One more '+s+'" onclick="put(names['+i+'],box[names['+i+']]+1)">+</button>';
if(HOW=='number')return '<input type="number" min="0" max="12" style="width:60px" aria-label="How many '+s+'" value="'+n+'" onchange="put(names['+i+'],this.value)">';
var o='';for(var k=0;k<=12;k++)o+='<option'+(k==n?' selected':'')+'>'+k+'</option>';return '<select aria-label="How many '+s+'" onchange="put(names['+i+'],this.value)">'+o+'</select>'}
var names=[];function draw(){names=Object.keys(box);$('list').innerHTML=names.map(function(s,i){return '<div class="i"><b>'+s[0].toUpperCase()+s.slice(1)+'</b><span>'+ctl(s,i)+'</span> <button aria-label="Remove '+s+'" onclick="put(names['+i+'],0)">Remove</button></div>'}).join('');
$('more').innerHTML='<option value="">Add something</option>'+STOCK.filter(function(s){return !box[s]}).map(function(s){return '<option value="'+s+'">'+s[0].toUpperCase()+s.slice(1)+'</option>'}).join('');$('said').textContent=''}
function add(){var s=$('more').value;if(s)put(s,1)}
function keep(){save({box:box,day:$('day').value});$('said').textContent='Saved. See you '+$('day').value+'.'}
draw()'''.replace('BOX', json.dumps(box)).replace('ALL', json.dumps(sorted(STOCK))).replace('HOW', json.dumps(ctl))
    html = f'<!doctype html><html lang="en"><head><title>{farm}</title><style>{r.choice(LOOKS)} button,select,input{{font:inherit}}</style></head><body><h1>{farm}</h1><h2>Your box for next week</h2><div id="list"></div><p><select id="more" aria-label="Add something"></select> <button onclick="add()">Add</button></p><p><label>Drop off on <select id="day">' + ''.join(f'<option{" selected" if d == day0 else ""}>{d}</option>' for d in ['Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday']) + f'</select></label></p><p><button onclick="keep()">{r.choice(["Save my box", "Update box", "Save changes"])}</button> <span id="said"></span></p><script>{js}</script></body></html>'
    say = r.choice([
        f"Next week's veg box needs changing. Make it {to} {up}, take the {off} off completely, and add {some(more)} of {add}. Bring it {day1} instead of {day0}. Save it.",
        f"We've still got tons of {off} so we don't want any of that next time. But we ran out of {up}, get {to} of those. And could we have {add} too, {more} of them. Oh and can they come {day2}, wait, I'm out {day2}, {day1}. Save the box when it's right.",
        [f"Take {off} out of my box and put the {up} up to {to}, then save it.", f"Sorry, also {some(more)} of {add}, and change the day to {day1}. Save again."]])
    def setup(b): b.page('index', html); b.browse()
    def check(b):
        got = b.saved()
        if not got: return 'nothing was saved'
        return None if got[-1] == want else f'saved {got[-1]}'
    def solve(b): b.save(want)
    return Task(r.choice(['Veg box bits', 'Farm order papers']), say, setup, check, solve)
