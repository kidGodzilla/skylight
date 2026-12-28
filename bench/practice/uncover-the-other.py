from kit import Task
CATEGORY = 'windows'
PAIRS = [('jam method', 'shopping', 'Boil the plums for ten minutes.\nAdd the sugar.\nStir until it wrinkles on a cold plate.', 'plums\nsugar\nwax discs\nlabels'),
         ('chords', 'verses', 'Verse: G, C, G, D\nChorus: C, D, G', 'The lamps are lit along the quay\nAnd no one waits but you and me'),
         ('clues', 'crossword notes', '4 across: a wading bird (5)\n9 down: not quite a lie (4)', 'heron?\nfibs?')]
def make(r):
    folder, (top, under, t1, t2) = r.choice(['Two page reading', 'Side papers']), r.choice(PAIRS)
    if r.random() < .5: top, under, t1, t2 = under, top, t2, t1
    side = r.choice(['right', 'left']); far = 'left' if side == 'right' else 'right'
    w, h, dy = r.uniform(.36, .42), r.uniform(.45, .65), r.uniform(.05, .2); tw, th = r.uniform(.3, .38), r.uniform(.4, .6)
    say = r.choice([f"The {top} window is sitting on top of the {under} one. Shove it over to the {side} so I can see both.", f"I can't read my {under}, {top} is in the way. Move {top} across to the {side} side of the screen and leave {under} where it is.",
                    f"Can you get {top} off {under}? There's loads of room on the {side}.",
                    f"I want {top} and {under} both showing, they're on top of each other at the moment. {under[0].upper() + under[1:]} is fine there, so it's {top} that wants to go to the {side}."])
    find = 'on run a\ntell application "TextEdit"\nrepeat with w in (get windows)\ntry\nif (path of document of w) ends with (item 1 of a) then\n'
    done = '\nend if\nend try\nend repeat\nend tell\nreturn ""\nend run'
    def put(b, name, box): b.script(find + 'set bounds of w to {(item 2 of a) as integer, (item 3 of a) as integer, (item 4 of a) as integer, (item 5 of a) as integer}\nreturn "ok"' + done, f'/{folder}/{name}.txt', *map(round, box))
    def where(b, name):
        o = b.script(find + 'if miniaturized of w then return ""\nset q to bounds of w\nreturn ((item 1 of q) as text) & "," & (item 2 of q) & "," & (item 3 of q) & "," & (item 4 of q)' + done, f'/{folder}/{name}.txt')
        return [int(float(x)) for x in o.split(',')] if o else None
    def spot(b, side, width, height, down):
        s = b.screen()['screen']; x0 = s['x'] + 8 if side == 'left' else s['x'] + s['w'] * (1 - width) - 8; y0 = s['y'] + s['h'] * down + 8
        return [x0, y0, x0 + s['w'] * width, y0 + s['h'] * height]
    def setup(b):
        b.write(f'{top}.txt', t1 + '\n'); b.write(f'{under}.txt', t2 + '\n')
        b.open(f'{under}.txt', app='TextEdit'); put(b, under, spot(b, far, w, h, dy))
        b.open(f'{top}.txt', app='TextEdit'); put(b, top, spot(b, far, tw, th, dy + .04))
        b.keep['under'] = where(b, under)
    def check(b):
        s, a, u, was = b.screen()['screen'], where(b, top), where(b, under), b.keep['under']
        if not a or not u: return 'one of the windows is gone or put away'
        if max(abs(p - q) for p, q in zip(u, was)) > 25: return f'{under} was moved'
        over = max(0, min(a[2], u[2]) - max(a[0], u[0])) * max(0, min(a[3], u[3]) - max(a[1], u[1]))
        if over > .08 * (u[2] - u[0]) * (u[3] - u[1]): return f'{top} still covers part of {under}'
        mid = (a[0] + a[2]) / 2 - (s['x'] + s['w'] / 2)
        if (mid > 0) != (side == 'right'): return f'{top} is not on the {side}'
        seen = max(0, min(a[2], s['x'] + s['w']) - max(a[0], s['x']))
        return None if seen > .7 * (a[2] - a[0]) else f'{top} is mostly off the screen'
    def solve(b): put(b, top, spot(b, side, tw, th, dy))
    return Task(folder, say, setup, check, solve)
