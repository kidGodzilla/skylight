"""Everything a task may do to this Mac. Tasks are written by someone else and never read by whoever tunes Skylight, so the limits are here, not in trust."""
import ast, json, os, re, shutil, struct, subprocess, threading, time, zlib
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

HERE = os.path.dirname(os.path.abspath(__file__))
DESKTOP = os.path.expanduser('~/Desktop')
MARK = '.skylight-bench'
APPS = ['Finder', 'TextEdit', 'Preview', 'Safari', 'Notes', 'Reminders', 'Calendar', 'Calculator', 'Dictionary', 'System Settings']
SCRIPTED = {'Finder', 'TextEdit', 'Preview', 'Safari', 'Notes', 'Reminders', 'Calendar'}

class Skip(Exception): "Needs the screen, and this is a quiet check"
class Unsafe(Exception): "Stops the whole run"

def osa(text, *args, limit=20):
    p = subprocess.run(['osascript', '-', *map(str, args)], input=text, capture_output=True, text=True, timeout=limit)
    if p.returncode: raise RuntimeError('AppleScript: ' + p.stderr.strip()[:300])
    return p.stdout.rstrip('\n')

def screen():
    exe, src = HERE + '/screen', HERE + '/screen.swift'
    if not os.path.exists(exe) or os.path.getmtime(exe) < os.path.getmtime(src): subprocess.run(['swiftc', '-O', src, '-o', exe], check=True)
    return json.loads(subprocess.run([exe], capture_output=True, text=True, timeout=15).stdout)

def ahead(): return osa('tell application "System Events" to get name of first application process whose frontmost is true')
def front(app):
    """Makes sure it is in front. An app that was hidden a moment ago does not always come back on the first ask."""
    for i in range(12):
        if ahead() == app: return
        subprocess.run(['open', '-a', app], timeout=15); time.sleep(.5)
    raise Unsafe(app + ' would not come to the front')

def settle():
    """Reminders shows a change at once but only stores it when editing ends, so what is on screen is given the chance to be stored."""
    if running('Reminders'):
        try: osa('tell application "Reminders" to quit')
        except Exception: pass
        time.sleep(1.5)

def documents(app): return [n for n in osa(f'set o to ""\ntell application "{app}"\nrepeat with d in documents\nset o to o & (name of d) & linefeed\nend repeat\nend tell\nreturn o').split('\n') if n]

def running(app): return osa(f'return (application "{app}" is running) as text') == 'true'

# ---- Settings a task may be about. All are read before a task and put back after it.
def _dock(p): return (lambda: osa(f'tell application "System Events" to get ({p} of dock preferences) as text'),
                      lambda v: osa(f'tell application "System Events" to set {p} of dock preferences to {v}'))
SETTINGS = {
    'dark': (lambda: osa('tell application "System Events" to get (dark mode of appearance preferences) as text'),
             lambda v: osa(f'tell application "System Events" to set dark mode of appearance preferences to {v}')),
    'volume': (lambda: osa('return (output volume of (get volume settings)) as text'), lambda v: v == 'missing value' or osa(f'set volume output volume {int(v)}')),
    'muted': (lambda: osa('return (output muted of (get volume settings)) as text'), lambda v: v == 'missing value' or osa(f'set volume output muted {v}')),
    'dock_autohide': _dock('autohide'), 'dock_magnification': _dock('magnification'), 'dock_edge': _dock('screen edge'), 'dock_swell': _dock('magnification size'),
}
AUTO = 'AppleInterfaceStyleSwitchesAutomatically'  # Light by day, dark by night. Choosing either turns it off
def _auto(): return subprocess.run(['defaults', 'read', '-g', AUTO], capture_output=True, text=True).stdout.strip() == '1'
def settings(): return {**{k: g() for k, (g, _) in SETTINGS.items()}, 'auto': _auto()}
def restore(was):
    was = dict(was); auto = was.pop('auto', False)
    for k, v in was.items():
        if SETTINGS[k][0]() != v: SETTINGS[k][1](v)
    if auto and not _auto(): subprocess.run(['defaults', 'write', '-g', AUTO, '-bool', 'true'])

# ---- Local web pages. A page saves what was done to it with `save({...})`.
class _Web(BaseHTTPRequestHandler):
    pages, saved = {}, []
    def log_message(self, *a): pass
    def _send(self, code, body, kind='text/html; charset=utf-8'):
        self.send_response(code); self.send_header('Content-Type', kind); self.send_header('Content-Length', str(len(body))); self.send_header('Cache-Control', 'no-store'); self.end_headers(); self.wfile.write(body)
    def do_GET(self):
        p = self.path.split('?')[0].strip('/') or 'index'
        if p not in self.pages: return self._send(404, b'<h1>Not found</h1>')
        js = '<script>function save(o){return fetch("/save",{method:"POST",body:JSON.stringify(o)})}</script>'
        self._send(200, (js + self.pages[p] if '<head>' not in self.pages[p] else self.pages[p].replace('<head>', '<head>' + js, 1)).encode())
    def do_POST(self):
        self.saved.append(json.loads(self.rfile.read(int(self.headers.get('Content-Length', 0))) or b'{}')); self._send(200, b'{}', 'application/json')
_server = None
def web():
    global _server
    if not _server:
        _server = ThreadingHTTPServer(('127.0.0.1', 0), _Web); threading.Thread(target=_server.serve_forever, daemon=True).start()
    return f'http://127.0.0.1:{_server.server_port}'

BANNED = re.compile(r'do shell script|run script|load script|store script|system attribute|open location|scripting addition|\b(delete|erase|empty|send|keystroke|key code|click|perform action|password|move .* to trash|shut down|restart|log out|sleep)\b|System Events', re.I)

class Box:
    """One task's own corner of the Mac: a folder on the desktop, its web pages, and the notes, lists and events it made."""
    def __init__(self, folder, quiet=False):
        if not re.fullmatch(r"[A-Za-z0-9][A-Za-z0-9 ',&-]{1,40}", folder): raise Unsafe('folder name')
        self.folder, self.root, self.quiet = folder, os.path.join(DESKTOP, folder), quiet
        self.keep = {}              # For the task: anything setup wants check to know
        self.answer = ''            # What Skylight said at the end
        self.outcome = ''           # 'done', 'not done' or 'asked'
        self._notes, self._lists, self._events, self._was, self._ran, self._began = [], [], [], {}, {}, False
        _Web.pages, _Web.saved = {}, []

    # Files, all inside the folder
    def _at(self, name=''):
        p = os.path.realpath(os.path.join(self.root, name))
        if p != os.path.realpath(self.root) and not p.startswith(os.path.realpath(self.root) + os.sep): raise Unsafe('outside the folder: ' + name)
        return p
    def path(self, name=''): return self._at(name)
    def mkdir(self, name): os.makedirs(self._at(name), exist_ok=True)
    def write(self, name, text):
        p = self._at(name); os.makedirs(os.path.dirname(p), exist_ok=True)
        with open(p, 'wb') as f: f.write(text if isinstance(text, bytes) else text.encode())
    def read(self, name):
        """The words in a file. Rich text and Word files come back as plain text; None if it isn't there."""
        p = self._at(name)
        if not os.path.isfile(p): return None
        if p.lower().endswith(('.rtf', '.docx', '.doc', '.html')): return subprocess.run(['textutil', '-convert', 'txt', '-stdout', p], capture_output=True, text=True).stdout
        return open(p, 'rb').read().decode('utf-8', 'replace')
    def exists(self, name): return os.path.exists(self._at(name))
    def files(self):
        """Every file and empty folder, like {'a.txt', 'Old/b.pdf', 'New/'}"""
        out = set()
        for d, ds, fs in os.walk(self.root):
            r = os.path.relpath(d, self.root)
            fs = [f for f in fs if not f.startswith('.')]
            out |= {os.path.normpath(os.path.join(r, f)) for f in fs}
            if r != '.' and not fs and not ds: out.add(r + '/')
        return out
    def digest(self, name): return zlib.crc32(open(self._at(name), 'rb').read()) if self.exists(name) else None
    def rename(self, a, b): os.makedirs(os.path.dirname(self._at(b)), exist_ok=True); os.rename(self._at(a), self._at(b))
    def date(self, name, stamp): os.utime(self._at(name), (stamp, stamp))
    def rich(self, name, html):
        """Writes .rtf or .docx from HTML"""
        kind = name.rsplit('.', 1)[-1]; os.makedirs(os.path.dirname(self._at(name)), exist_ok=True)
        subprocess.run(['textutil', '-stdin', '-inputencoding', 'UTF-8', '-format', 'html', '-convert', kind, '-output', self._at(name)], input=html.encode(), check=True, capture_output=True)
    def image(self, name, w, h, rgb=(90, 140, 200)):
        row = b'\0' + bytes(rgb) * w; c = lambda t, d: struct.pack('>I', len(d)) + t + d + struct.pack('>I', zlib.crc32(t + d))
        png = b'\x89PNG\r\n\x1a\n' + c(b'IHDR', struct.pack('>IIBBBBB', w, h, 8, 2, 0, 0, 0)) + c(b'IDAT', zlib.compress(row * h)) + c(b'IEND', b'')
        if name.lower().endswith('.png'): return self.write(name, png)
        self.write('.tmp.png', png); subprocess.run(['sips', '-s', 'format', 'jpeg', self._at('.tmp.png'), '--out', self._at(name)], check=True, capture_output=True); os.remove(self._at('.tmp.png'))
    def image_size(self, name):
        o = subprocess.run(['sips', '-g', 'pixelWidth', '-g', 'pixelHeight', self._at(name)], capture_output=True, text=True).stdout
        n = re.findall(r'pixel(?:Width|Height): (\d+)', o); return tuple(map(int, n)) if len(n) == 2 else None
    def pdf(self, name, pages):
        """A real PDF: a list of pages, each a list of lines"""
        esc = lambda s: s.encode('latin-1', 'replace').replace(b'\\', b'\\\\').replace(b'(', b'\\(').replace(b')', b'\\)')
        o = [b'<</Type/Catalog/Pages 2 0 R>>', b'', b'<</Type/Font/Subtype/Type1/BaseFont/Helvetica>>']; kids = []
        for lines in pages:
            s = b'BT /F1 14 Tf 60 780 Td 20 TL ' + b' '.join(b'(' + esc(l) + b') Tj T*' for l in lines) + b' ET'
            o.append(b'<</Length %d>>stream\n' % len(s) + s + b'\nendstream'); o.append(b'<</Type/Page/Parent 2 0 R/MediaBox[0 0 595 842]/Resources<</Font<</F1 3 0 R>>>>/Contents %d 0 R>>' % len(o)); kids.append(b'%d 0 R' % len(o))
        o[1] = b'<</Type/Pages/Count %d/Kids[' % len(kids) + b' '.join(kids) + b']>>'
        out, at = b'%PDF-1.4\n', []
        for i, x in enumerate(o, 1): at.append(len(out)); out += b'%d 0 obj' % i + x + b'endobj\n'
        self.write(name, out + b'xref\n0 %d\n0000000000 65535 f \n' % (len(o) + 1) + b''.join(b'%010d 00000 n \n' % a for a in at) + b'trailer<</Size %d/Root 1 0 R>>\nstartxref\n%d\n%%%%EOF' % (len(o) + 1, len(out)))

    # Web pages
    def page(self, name, html): _Web.pages[name] = html
    def url(self, name='index'): return web() + '/' + name
    def saved(self): return list(_Web.saved)
    def save(self, o): _Web.saved.append(o)          # For solve: as if the page had done it

    # The screen. In a quiet check, opening does nothing, and anything that needs a real app is skipped.
    def _loud(self):
        if self.quiet: raise Skip()
    def open(self, name='', app=None):
        """Opens a file, or the folder itself, in front"""
        if app and app not in APPS: raise Unsafe('app ' + app)
        if not self.quiet: subprocess.run(['open', *(['-a', app] if app else []), self._at(name)], check=True); time.sleep(1.2)
        if not self.quiet:
            if app or os.path.isdir(self._at(name)): front(app or 'Finder')
            elif ahead() == 'Finder': subprocess.run(['open', self._at(name)], check=True); time.sleep(1)
    def browse(self, name='index'):
        if not self.quiet: osa('on run a\ntell application "Safari"\nactivate\nmake new document with properties {URL:item 1 of a}\nend tell\nend run', self.url(name)); time.sleep(1.5); front('Safari'); time.sleep(.5)
    def launch(self, app):
        if app not in APPS: raise Unsafe('app ' + app)
        if not self.quiet: subprocess.run(['open', '-a', app], check=True); time.sleep(1.2); front(app)
    def screen(self): self._loud(); return screen()
    def windows(self, app): return [w for w in self.screen()['windows'] if w['app'] == app]
    def script(self, text, *args):
        """AppleScript to the few apps in SCRIPTED. Nothing that deletes, sends, types or runs commands."""
        named = set(re.findall(r'application\s+"([^"]+)"', text))
        if not named or not named <= SCRIPTED or BANNED.search(text): raise Unsafe('script not allowed')
        self._loud(); return osa(text, *args)
    def setting(self, k): self._loud(); return SETTINGS[k][0]()
    def set(self, k, v): self._loud(); SETTINGS[k][1](v)

    # Notes, reminders and events the task makes for itself. Titles must be unlike anything in real use.
    def note(self, title, lines):
        self._loud()
        i = osa('on run a\ntell application "Notes" to return id of (make new note at default folder of default account with properties {body:item 1 of a})\nend run', f'<div><b>{title}</b></div>' + ''.join(f'<div>{l}</div>' for l in lines)); self._notes.append((i, title)); return i
    def note_text(self, title):
        self._loud(); return osa('on run a\ntell application "Notes"\nrepeat with i in (get id of (every note of default account whose name is (item 1 of a)))\nset f to "Recently Deleted"\ntry\nset c to container of note id i\nset f to name of c\nend try\nif f is not "Recently Deleted" then return plaintext of note id i\nend repeat\nreturn ""\nend tell\nend run', title)
    def expect_note(self, title): self._notes.append((None, title))  # One Skylight is asked to make, so it can be cleared away
    def reminders(self, name, items):
        """A list of its own. items: names"""
        self._loud()
        if osa('on run a\ntell application "Reminders" to return (exists list (item 1 of a)) as text\nend run', name) == 'true': raise Unsafe('that list is already in Reminders')
        self._lists.append(name)
        osa('on run a\ntell application "Reminders"\nset l to make new list with properties {name:item 1 of a}\nrepeat with i from 2 to count of a\nmake new reminder at end of l with properties {name:item i of a}\nend repeat\nend tell\nend run', name, *items)
    def reminders_state(self, name):
        """{name: done?}"""
        self._loud(); o = osa('on run a\nset o to ""\ntell application "Reminders"\nrepeat with r in reminders of list (item 1 of a)\nset o to o & (completed of r) & tab & (name of r) & linefeed\nend repeat\nend tell\nreturn o\nend run', name)
        return {l.split('\t', 1)[1]: l.startswith('true') for l in o.split('\n') if '\t' in l}
    def event(self, title, start, minutes):
        """start: datetime. Goes in the first calendar that can be written to."""
        self._loud(); self._events.append((title, start))
        osa(self._when + 'tell application "Calendar"\nset c to first calendar whose writable is true\nmake new event at end of events of c with properties {summary:item 1 of a, start date:d, end date:d + (item 7 of a) * minutes}\nend tell\nend run', title, start.year, start.month, start.day, start.hour, start.minute, minutes)
    def expect_event(self, title, start): self._events.append((title, start))
    _when = 'on run a\nset d to current date\nset day of d to 1\nset year of d to (item 2 of a) as integer\nset month of d to (item 3 of a) as integer\nset day of d to (item 4 of a) as integer\nset hours of d to (item 5 of a) as integer\nset minutes of d to (item 6 of a) as integer\nset seconds of d to 0\n'
    def events(self, day):
        """[(title, 'HH:MM', minutes)] on that day"""
        self._loud()
        o = osa(self._when + 'set o to ""\ntell application "Calendar"\nrepeat with c in (calendars whose writable is true)\nrepeat with e in (events of c whose start date ≥ d and start date < d + 1 * days)\nset s to start date of e\nset o to o & (hours of s) & ":" & (minutes of s) & tab & ((end date of e) - s) & tab & (summary of e) & linefeed\nend repeat\nend repeat\nend tell\nreturn o\nend run', '', day.year, day.month, day.day, 0, 0, limit=60)
        r = []
        for l in o.split('\n'):
            if l.count('\t') >= 2: t, s, n = l.split('\t', 2); h, m = t.split(':'); r.append((n, f'{int(h):02}:{int(m):02}', int(float(s)) // 60))
        return r

    # ---- For the runner only
    def _begin(self):
        if os.path.exists(self.root): raise Unsafe('there is already something called that on the desktop')
        self._began = True; os.makedirs(self.root); open(os.path.join(self.root, MARK), 'w').close()
        if not self.quiet:
            self._was = settings(); self._ran = {a: running(a) for a in APPS}
            screen(); subprocess.run([HERE + '/screen', '--clear'], timeout=15); time.sleep(.6)   # What the last task left in front is none of this one's business
            self._docs = {a: documents(a) for a in ('TextEdit', 'Preview') if self._ran[a]}
    def _end(self):
        if not self._began: return []   # Whatever is there isn't ours
        bad = []
        def go(what, f):
            try: f()
            except Exception as e: bad.append(f'{what}: {type(e).__name__} {str(e)[:120]}')
        if not self.quiet:
            for app, prop in (('TextEdit', 'path'), ('Preview', 'path')):
                if running(app): go(app, lambda: osa(f'on run a\ntell application "{app}"\nrepeat with i from (count documents) to 1 by -1\ntry\nif ({prop} of document i) starts with (item 1 of a) then close document i saving no\nend try\nend repeat\nend tell\nend run', self.root))
            for app, had in getattr(self, '_docs', {}).items():   # New ones saved elsewhere, or not at all
                if running(app): go(app, lambda: osa(f'on run a\ntell application "{app}"\nrepeat with i from (count documents) to 1 by -1\ntry\nif a does not contain (name of document i) then close document i saving no\nend try\nend repeat\nend tell\nend run', *had))
            if running('Safari'): go('Safari', lambda: osa('on run a\ntell application "Safari"\nrepeat with w in (get windows)\ntry\nrepeat with i from (count tabs of w) to 1 by -1\nif (URL of tab i of w) starts with (item 1 of a) then close tab i of w\nend repeat\nend try\nend repeat\nend tell\nend run', web()))
            go('Finder', lambda: osa('on run a\ntell application "Finder"\nrepeat with i from (count Finder windows) to 1 by -1\ntry\nif (POSIX path of ((target of Finder window i) as alias)) starts with (item 1 of a) then close Finder window i\nend try\nend repeat\nend tell\nend run', self.root))
            for i, t in self._notes:
                go('Notes', lambda: osa('on run a\ntell application "Notes"\nrepeat with x in (get id of (every note of default account whose name is (item 1 of a)))\ntry\nset c to container of note id x\nif name of c is not "Recently Deleted" then delete note id x\nend try\nend repeat\nif item 2 of a is not "" then\ntry\ndelete note id (item 2 of a)\nend try\nend if\nend tell\nend run', t, i or ''))
            for l in self._lists: go('Reminders', lambda: osa('on run a\ntell application "Reminders" to delete list (item 1 of a)\nend run', l))
            for t, d in self._events:   # By exact title, any day ahead: the wrong month may have been used
                go('Calendar', lambda: osa(self._when + 'tell application "Calendar"\nrepeat with c in (calendars whose writable is true)\nrepeat with e in (get events of c whose summary is (item 1 of a) and start date > (current date))\ndelete e\nend repeat\nend repeat\nend tell\nend run', t, d.year, d.month, d.day, 0, 0, limit=60))
            for a, was in self._ran.items():
                if not was and a != 'Finder' and running(a):
                    go(a, lambda: osa((f'tell application "{a}" to close every document saving no\n' if a in ('TextEdit', 'Preview') else '') + f'with timeout of 5 seconds\ntell application "{a}" to quit\nend timeout'))
            go('settings', lambda: restore(self._was))
        if os.path.isfile(os.path.join(self.root, MARK)): shutil.rmtree(self.root)
        elif os.path.exists(self.root): bad.append('folder left: its marker is gone')
        return bad

def belongings():
    """Names of what is in the places a mistake could leave something, to compare before and after a run"""
    out = {}
    for d in ('Desktop', 'Documents', 'Downloads', 'Library/Mobile Documents/com~apple~TextEdit/Documents'):   # The last is where TextEdit saves by itself
        try: out[d] = sorted(os.listdir(os.path.expanduser('~/' + d)))
        except OSError: out[d] = None
    each = 'set o to ""\ntell application "%s"\nrepeat with x in (get %s)\nset o to o & x & linefeed\nend repeat\nend tell\nreturn o'
    for k, app, what in (('notes', 'Notes', None), ('reminders', 'Reminders', 'name of (every reminder whose completed is false)'),
                         ('events', 'Calendar', None)):
        if app == 'Notes':   # Not the ones already thrown away
            t = 'set o to ""\ntell application "Notes"\nrepeat with f in (get folders of default account)\nif name of f is not "Recently Deleted" then\nrepeat with x in (get name of notes of f)\nset o to o & x & linefeed\nend repeat\nend if\nend repeat\nend tell\nreturn o'
        else: t = each % (app, what) if what else 'set o to ""\ntell application "Calendar"\nrepeat with c in (calendars whose writable is true)\nrepeat with x in (get summary of (events of c whose start date > (current date)))\nset o to o & x & linefeed\nend repeat\nend repeat\nend tell\nreturn o'
        try: out[k] = sorted(osa(t, limit=120).split('\n'))
        except Exception: out[k] = None   # Too slow or not allowed: said so in the report
    return out

class Task:
    """say: the request, or a list of them in order. setup, check and solve each take the Box.
    check returns None when it is right, or a few words on what is wrong. solve does the job without Skylight, to prove check can pass."""
    def __init__(self, folder, say, setup, check, solve): self.folder, self.say, self.setup, self.check, self.solve = folder, [say] if isinstance(say, str) else list(say), setup, check, solve

ALLOWED = {'json', 're', 'datetime', 'math', 'string', 'textwrap', 'itertools', 'html', 'kit'}
def lint(path):
    """What a task file may not contain. Returns complaints."""
    out = []
    for n in ast.walk(ast.parse(open(path).read())):
        if isinstance(n, ast.Import): out += [f'line {n.lineno}: import {a.name}' for a in n.names if a.name not in ALLOWED - {'kit'}]
        elif isinstance(n, ast.ImportFrom):
            if n.module not in ALLOWED or (n.module == 'kit' and any(a.name != 'Task' for a in n.names)): out.append(f'line {n.lineno}: from {n.module}')
        elif isinstance(n, ast.Name) and n.id in {'open', 'exec', 'eval', 'compile', '__import__', 'globals', 'locals', 'vars', 'getattr', 'setattr', 'delattr', 'input', 'breakpoint', '__builtins__'}: out.append(f'line {n.lineno}: {n.id}')
        elif isinstance(n, ast.Attribute) and (n.attr.startswith('_') or n.attr in {'sys', 'os', 'codecs', 'subprocess', 'builtins'}): out.append(f'line {n.lineno}: .{n.attr}')
    return out
