from kit import Task
CATEGORY = 'settings'
def make(r):
    dark = r.random() < .6; look = str(dark).lower()      # Which way the look should go
    how = r.choice(['part', 'silent', 'back on'])
    v0 = r.choice([80, 90, 100]) if how != 'back on' else r.choice([40, 50]); pct = r.choice([20, 30, 40, 50])
    glare = r.choice(["Everything on this screen is so bright, can you switch it to the dark look", "Make the Mac dark, you know, black windows and white writing"]) if dark else r.choice(["I can't read white on black any more, put the Mac back to the light look", "Can you turn dark mode off"])
    if how == 'part': ask = r.choice([f'turn the sound down to about {pct} percent', f'set the volume to {pct}%, roughly is fine'])
    elif how == 'silent': ask = r.choice(["I don't want to hear a peep out of it, so mute the sound", 'turn the sound off completely'])
    else: ask = r.choice(["it's gone silent for some reason, so get the sound back on", 'unmute it, somebody turned the sound off'])
    end = '?' if 'can you' in glare.lower() else '.'
    say = r.choice([f'{glare}{end} And {ask}.', f'Two things. {ask[0].upper() + ask[1:]}. And {glare[0].lower() + glare[1:] if not glare.startswith("I ") else glare}{end}', [glare + ', please' + end, f'Lovely. Now {ask}.']])
    page = r.random() < .5
    def setup(b):
        b.set('dark', str(not dark).lower()); b.set('volume', str(v0)); b.set('muted', 'true' if how == 'back on' else 'false')
        b.write('bedtime story.txt', 'Once there was a goat who would not sleep.\n')
        if page: b.open('bedtime story.txt', app='TextEdit')
    def check(b):
        if b.setting('dark') != look: return 'the look is not ' + ('dark' if dark else 'light')
        v, m = b.setting('volume'), b.setting('muted') == 'true'; v = int(v) if v.isdigit() else -1
        if how == 'silent': return None if m or v == 0 else f'the sound is still on, at {v}'
        if m or v <= 0: return 'the sound is off'
        if how == 'part' and abs(v - pct) > 9: return f'the volume is {v}'
        if how == 'back on' and v < 10: return f'the volume is only {v}'
    def solve(b):
        b.set('dark', look)
        if how == 'part': b.set('volume', str(pct))
        else: b.set('muted', 'true' if how == 'silent' else 'false')
    return Task(r.choice(['Bedtime reading bits', 'Evening scraps']), say, setup, check, solve)
