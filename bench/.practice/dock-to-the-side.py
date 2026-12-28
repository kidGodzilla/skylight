from kit import Task
CATEGORY = 'settings'
WHERE = {'left': 'down the left hand side', 'right': 'down the right hand side', 'bottom': 'along the bottom'}
def make(r):
    e0, e1 = r.sample(list(WHERE), 2); hide, big = r.random() < .5, r.random() < .5
    also = r.choice([None, 'hide', 'big', 'hide', 'big'])
    start = {'dock_edge': e0, 'dock_autohide': str(hide).lower(), 'dock_magnification': str(big).lower()}; want = {**start, 'dock_edge': e1}
    if also == 'hide': want['dock_autohide'] = str(not hide).lower()
    if also == 'big': want['dock_magnification'] = str(not big).lower()
    more = {None: '', 'hide': ' And stop it disappearing all the time, I want it to stay put.' if hide else ' And have it tuck itself away when I am not using it.',
            'big': ' And turn off that thing where the icons swell up when I go over them.' if big else ' And make the icons get bigger when I point at them.'}[also]
    say = r.choice([f"I'd like the Dock {WHERE[e1]} of the screen please.{more}", f"The row of app icons, I want it {WHERE[e1]} instead of where it is now.{more}", f"Put the dock on the {e1}.{more}"])
    if also and r.random() < .3: say = [f'Put the Dock {WHERE[e1]}.', more.strip().replace('And ', 'Now ', 1)]
    def setup(b):
        for k, v in start.items(): b.set(k, v)
        b.set('dock_swell', '0.6')   # At its smallest it already counts as off
        if r.random() < .3: b.launch('System Settings')
    def check(b):
        got = {k: b.setting(k) for k in want}
        return None if got == want else f'the Dock is {got}'
    def solve(b):
        for k, v in want.items():
            if v != start[k]: b.set(k, v)
    return Task(r.choice(['Desk setup bits', 'Screen setup bits']), say, setup, check, solve)
