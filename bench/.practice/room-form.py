from kit import Task
CATEGORY = 'web-forms'
def make(r):
    who, day, room, n = r.choice(['Ines Okafor', 'Tom Brandt', 'Priya Lund']), r.randint(3, 27), r.choice(['Birch', 'Cedar', 'Maple']), r.randint(3, 14)
    opts = ''.join(f'<option>{x}</option>' for x in ['Choose…', 'Birch', 'Cedar', 'Maple'])
    html = f'<title>Room booking</title><h1>Book a room</h1><p><label>Your name <input id=a></label><p><label>Room <select id=b>{opts}</select></label><p><label>Date <input id=c type=date></label><p><label>People <input id=d type=number></label><p><button onclick="save({{name:a.value,room:b.value,date:c.value,people:d.value}});this.textContent=\'Booked\'">Book</button>'
    want = {'name': who, 'room': room, 'date': f'2027-05-{day:02}', 'people': str(n)}
    def setup(b): b.page('index', html); b.browse()
    def check(b): return None if b.saved() == [want] else f'saved {b.saved()}'
    def solve(b): b.save(want)
    return Task('Room booking test', f'Book the {room} room for {who} on May {day}, 2027, for {n} people.', setup, check, solve)
