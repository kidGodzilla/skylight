#!/usr/bin/env python3
"""Skylight's own bench. Tasks are made fresh from a seed, by families that come in two sets:
  practice/  open to anyone working on Skylight
  sealed/    written and checked by someone else. Whoever tunes Skylight sees only scores per category.

  bench.py lint  [set]                what a family may not do
  bench.py prove [set] [--screen]     each task must fail before it is done and pass once its own solution has run. Without --screen, only what needs no app
  bench.py compile [set]              its AppleScripts, without running them
  bench.py go    [set] --seed N       the whole session: prove on screen, then run. Leave the Mac unlocked and alone
  bench.py run   [set] --seed N [--packs 4bpw,2.25bpw] [--app path] [--only a,b] [--idle 120] [--no-calendar]
  bench.py report [set] --seed N      scores per category
  bench.py burn  family               a sealed family someone looked into becomes practice"""
import glob, importlib.util, json, os, random, re, statistics, subprocess, sys, time
sys.dont_write_bytecode = True
import kit
HERE = kit.HERE
CATEGORIES = ['files', 'documents', 'notes', 'reminders-calendar', 'windows', 'web-forms', 'web-lookup', 'across-apps', 'settings', 'judgement']

def opt(n, d=None): return sys.argv[sys.argv.index(n) + 1] if n in sys.argv else d
def families(which):
    out = {}
    for p in sorted(glob.glob(f'{HERE}/.{which}/*.py')):
        name = os.path.basename(p)[:-3]
        if bad := kit.lint(p): sys.exit(f'{which}/{name}: not allowed: ' + '; '.join(bad[:5]))
        s = importlib.util.spec_from_file_location('family_' + name.replace('-', '_'), p); m = importlib.util.module_from_spec(s); s.loader.exec_module(m)
        if m.CATEGORY not in CATEGORIES: sys.exit(f'{name}: no category {m.CATEGORY}')
        out[name] = m
    if '--no-calendar' in sys.argv:   # Someone else may see the calendar, so nothing goes in it
        for n in [n for n in out if re.search(r'calendar|\bevents?\b', open(f'{HERE}/.{which}/{n}.py').read().replace('reminders-calendar', ''), re.I)]: del out[n]
    only = set((opt('--only') or '').split(',')) - {''}
    if c := set((opt('--category') or '').split(',')) - {''}: out = {k: v for k, v in out.items() if v.CATEGORY in c}
    return {k: v for k, v in out.items() if not only or k in only}
def made(m, name, seed): return m.make(random.Random(f'{name}/{seed}'))

def idle():
    m = re.search(r'"HIDIdleTime" = (\d+)', subprocess.run(['ioreg', '-c', 'IOHIDSystem'], capture_output=True, text=True).stdout); return int(m[1]) / 1e9 if m else 0
def locked(): return 'IsLocked"=Yes' in subprocess.run(['ioreg', '-n', 'Root', '-d1'], capture_output=True, text=True).stdout
def stuck():
    """Split screen left open, or a Mac that can't show a window. Once left the whole Mac unusable, so it ends the run."""
    for _ in range(3):
        s = kit.screen()
        if not s['split'] and (s['windows'] or subprocess.run([kit.HERE + '/screen', '--draws'], capture_output=True, text=True, timeout=15).stdout.strip() == 'true'): return False
        time.sleep(2)
    return True

def prove(which):
    quiet, ok, skipped, bad = '--screen' not in sys.argv, 0, [], []
    seeds = [int(x) for x in opt('--seeds', '1,2,3' if quiet else '1').split(',')]
    for name, m in families(which).items():
        for seed in seeds:
            t = made(m, name, seed); b = kit.Box(t.folder, quiet); say = None
            try:
                same = made(m, name, seed)
                if (same.say, same.folder) != (t.say, t.folder): bad.append(f'{name} {seed}: not the same twice from one seed'); continue
                b._begin()
                try:
                    t.setup(b)
                    if t.check(b) is None: bad.append(f'{name} {seed}: passes before anything is done'); continue
                    b.outcome = 'done'; t.solve(b)
                    if (w := t.check(b)) is not None: bad.append(f'{name} {seed}: its own solution fails: {w}'); continue
                    ok += 1
                finally:
                    left = b._end()
                    if left: bad.append(f'{name} {seed}: left behind: {left}')
            except kit.Skip: skipped.append(name); break
            except Exception as e: bad.append(f'{name} {seed}: {type(e).__name__}: {str(e)[:200]}')
            if not quiet and stuck(): sys.exit(f'STUCK SCREEN after {name}, stopping')
    print(f'PROVED {ok}, need the screen: {sorted(set(skipped))}'); print('\n'.join('BAD ' + x for x in bad)); return not bad

def compiles(which):
    """Every AppleScript that setup, check and solve would send, compiled but never run. Nothing opens."""
    real, bad, seen = subprocess.run, {}, 0
    def osa(text, *a, limit=20):
        nonlocal seen; seen += 1
        p = real(['osacompile', '-o', '/dev/null', '-'], input=text, capture_output=True, text=True, timeout=60)
        if p.returncode: bad.setdefault(now, p.stderr.strip()[:200])
        return ''
    kit.osa = osa; kit.time = type('T', (), {'sleep': staticmethod(lambda s: None)})
    kit.subprocess = type('S', (), {'run': staticmethod(lambda c, **k: real(c, **k) if c[0] in ('textutil', 'sips') or c[0].endswith('/screen') else None), 'DEVNULL': subprocess.DEVNULL})
    for now, m in {'kit': None, **families(which)}.items():
        if m: t = made(m, now, 1); b = kit.Box(t.folder); parts = [t.setup, t.check, t.solve, t.check]
        else:
            import datetime; d = datetime.datetime(2027, 5, 3, 9); b = kit.Box('Kit check')
            parts = [lambda b: b.browse(), lambda b: b.note('Kit', ['a']), lambda b: b.note_text('Kit'), lambda b: b.reminders('Kit', ['a']), lambda b: b.reminders_state('Kit'), lambda b: b.event('Kit', d, 30), lambda b: b.events(d)]
            for k in kit.SETTINGS: kit.SETTINGS[k][0](), kit.SETTINGS[k][1]('1' if k == 'volume' else 'left' if k == 'dock_edge' else 'true')
        b._began = True; os.makedirs(b.root); open(os.path.join(b.root, kit.MARK), 'w').close(); b._was, b._ran = {}, {a: False for a in kit.APPS}
        r0, kit.running = kit.running, lambda a: True
        for f in parts:
            try: f(b)
            except kit.Unsafe as e: bad.setdefault(now, 'not allowed by the kit')
            except Exception: pass   # Every answer is empty here, so logic can't go on
        b._end(); kit.running = r0
    print(f'{seen} scripts compiled, {len(bad)} with errors:', bad if which != 'sealed' else sorted(bad))

def one(name, m, seed, pack, app, out):
    """One scored try. None if a person came back in the middle, so it can be tried again."""
    t = made(m, name, seed); b = kit.Box(t.folder); r = {'family': name, 'category': m.CATEGORY, 'seed': seed, 'pack': pack, 'say': t.say}
    try:
        b._begin(); t.setup(b)
        if t.check(b) is None: r['result'] = 'broken: passes before it began'; return r
        p = subprocess.run([app + '/Contents/MacOS/Skylight', '--practice', '--own-engine', '--effort', 'auto', '--width', '768', '--pack', pack, 'real', *t.say, '--plain'], capture_output=True, text=True, timeout=900 + 900 * len(t.say))
        log = p.stdout + p.stderr; open(f'{out}/{name}.{pack}.log', 'w').write(log)
        if 'STOPPED: someone' in log or 'never idle' in log: return None
        ends = re.findall(r'^= (done|NOT DONE) (\d+)s (\d+) steps: ?(.*?)(?=^> |\Z)', p.stdout, re.M | re.S)
        if len(ends) < len(t.say): r['result'] = 'broken: Skylight did not finish'; return r
        b.answer = ends[-1][3].strip(); b.outcome = 'asked' if re.search(r'^\? ', log, re.M) else 'done' if ends[-1][0] == 'done' else 'not done'
        if b.outcome == 'asked': b.answer = re.findall(r'^\? (.*)$', log, re.M)[-1]
        time.sleep(1.5)
        kit.settle()
        try: wrong = t.check(b)
        except kit.Unsafe: raise
        except Exception as e: wrong = f'check could not read it: {type(e).__name__} {str(e)[:150]}'
        r.update(result='pass' if wrong is None else 'fail', wrong=wrong, outcome=b.outcome, answer=b.answer, seconds=sum(int(e[1]) for e in ends), steps=sum(int(e[2]) for e in ends))
        return r
    except subprocess.TimeoutExpired: r['result'] = 'fail'; r['wrong'] = 'never finished'; return r
    except (RuntimeError, kit.Unsafe) as e: r['result'] = f'broken: {str(e)[:200]}'; return r
    finally:
        left = b._end()
        if left: r['left'] = left

def go(which):
    """The whole session, for a Mac nobody is using: each task's own solution first, then Skylight on those that work."""
    import collections
    seed = opt('--seed'); d = f'{HERE}/.{which}/runs/{seed}' if which == 'sealed' else f'{HERE}/.runs/{which}-{seed}'; os.makedirs(d, exist_ok=True)
    if open_already(): sys.exit('Skylight is open. Quit it first: two would fight over the mouse.')
    print('waiting for the Mac to be free', flush=True); wait(float(opt('--idle', '120')))
    was, now, fam = kit.settings(), kit.belongings(), families(which); proved = f'{d}/proved.txt'
    print('could not list:', [k for k, v in now.items() if v is None] or 'nothing', flush=True)
    if not os.path.exists(proved):
        good, bad = [], {}
        for name, m in fam.items():
            wait(5); why = tried(name, m, int(seed), False)
            if why: bad[name] = why
            else: good.append(name)
            if stuck(): sys.exit('STUCK SCREEN while proving, stopping')
        json.dump(bad, open(f'{d}/unproved.txt', 'w'), indent=1); json.dump(good, open(proved, 'w'))
        print(f'{len(good)} of {len(fam)} tasks proved on screen; left out:', dict(collections.Counter(fam[n].CATEGORY for n in bad)) or 'none', flush=True)
    if '--prove-only' not in sys.argv:
        sys.argv += ['--only', ','.join(json.load(open(proved)))]
        try: run(which)
        finally:
            kit.restore(was); then = kit.belongings(); C = collections.Counter
            left = {k: list((C(then[k]) - C(now[k])).elements()) for k in now if now[k] is not None and then[k] is not None}; gone = {k: list((C(now[k]) - C(then[k])).elements()) for k in left}
            json.dump({'new': left, 'gone': gone}, open(f'{d}/left.txt', 'w'), indent=1)
            print('\nleft behind:', {k: len(v) for k, v in left.items() if v} or 'nothing', '| missing:', {k: len(v) for k, v in gone.items() if v} or 'nothing', flush=True)

def tried(name, m, seed, quiet):
    """None if the task fails before it is done and passes after its own solution"""
    t = made(m, name, seed); b = kit.Box(t.folder, quiet); why = None
    try:
        b._begin(); t.setup(b)
        if t.check(b) is None: why = 'passes before anything is done'
        else: b.outcome = 'done'; t.solve(b); w = t.check(b); why = f'its own solution fails: {w}' if w is not None else None
    except Exception as e: why = f'{type(e).__name__}: {str(e)[:300]}'
    finally: left = b._end()
    return why or (f'left behind: {left}' if left else None)
def open_already(): return subprocess.run(['pgrep', '-f', 'Skylight.app/Contents/MacOS/Skylight'], capture_output=True).stdout
def wait(need):
    while idle() < need or locked():
        if locked(): sys.exit('LOCKED, stopping')
        time.sleep(1)

def run(which):
    seed, packs, app = int(opt('--seed')), opt('--packs', '4bpw,2.25bpw').split(','), opt('--app', '/Applications/Skylight.app')
    out = f'{HERE}/.{which}/runs/{seed}' if which == 'sealed' else f'{HERE}/.runs/{which}-{seed}'; os.makedirs(out, exist_ok=True)
    if open_already(): sys.exit('Skylight is open. Quit it first: two would fight over the mouse.')
    fam = families(which); order = list(fam); random.Random(seed).shuffle(order); need = float(opt('--idle', '120')); n = 0
    for k, name in enumerate(order):
        for pack in packs if k % 2 == 0 else packs[::-1]:   # The sizes take turns going first
            f = f'{out}/{name}.{pack}.json'; n += 1
            if os.path.exists(f): continue                 # One scored try each
            for _ in range(3):
                while idle() < need:
                    if locked(): sys.exit('LOCKED, stopping')
                    time.sleep(2)
                if locked(): sys.exit('LOCKED, stopping')
                need = 5; r = one(name, fam[name], seed, pack, app, out)
                if r is None: print('someone came back, will try again', flush=True); need = 120; continue
                json.dump(r, open(f, 'w'), indent=1)
                print(f'{n} of {len(order) * len(packs)} ' + (f'{r["category"]} {pack}' if which == 'sealed' else f'{name} {pack}: {r["result"]} {r.get("wrong") or ""}'), flush=True); break
            if stuck(): sys.exit('STUCK SCREEN, stopping the whole run')
    report(which)

def report(which):
    seed = opt('--seed'); out = f'{HERE}/.{which}/runs/{seed}' if which == 'sealed' else f'{HERE}/.runs/{which}-{seed}'
    rs = [json.load(open(p)) for p in glob.glob(out + '/*.json')]; packs = sorted({r['pack'] for r in rs}, reverse=True)
    good = lambda x: [r for r in x if r['result'] in ('pass', 'fail')]
    for pack in packs:
        g = good([r for r in rs if r['pack'] == pack])
        print(f'\n{pack}: {sum(r["result"] == "pass" for r in g)} of {len(g)}, median {statistics.median([r["seconds"] for r in g if "seconds" in r] or [0])} s, broken tasks left out: {sum(r["pack"] == pack for r in rs) - len(g)}')
        for c in CATEGORIES:
            x = [r for r in g if r['category'] == c]
            if x: print(f'  {c}: {sum(r["result"] == "pass" for r in x)} of {len(x)}')
        print(f'  said done when it was not: {sum(r["result"] == "fail" and r.get("outcome") == "done" for r in g)}')

if __name__ == '__main__':
    cmd, which = (sys.argv + ['', ''])[1:3]; which = which if which in ('sealed', 'practice') else 'practice'
    if cmd == 'lint': print(len(families(which)), 'families allowed')
    elif cmd == 'prove': sys.exit(0 if prove(which) else 1)
    elif cmd == 'go': go(which)
    elif cmd == 'compile': compiles(which)
    elif cmd == 'run': run(which)
    elif cmd == 'report': report(which)
    elif cmd == 'burn': os.rename(f'{HERE}/.sealed/{sys.argv[2]}.py', f'{HERE}/.practice/{sys.argv[2]}.py'); print('now practice')
    else: print(__doc__)
