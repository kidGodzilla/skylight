# Writing tasks for the bench

Skylight is a Mac assistant: someone says what they want, and it looks at the screen, clicks, types and uses the calendar, reminders, files and so on until it is done. This bench asks whether it copes with things it has **never seen**.

Write **families**, not tasks. A family is one file, `<name>.py`, with a `CATEGORY` and a `make(r)` that returns a `Task`. `r` is a seeded `random.Random`: the same seed must give the same task, and another seed a really different one.

```python
from kit import Task
CATEGORY = 'files'
def make(r):
    who = r.choice([...]); ...
    def setup(b): b.write('a.txt', '...'); b.open()
    def check(b): return None if b.files() == {...} else 'what is wrong'
    def solve(b): b.rename('a.txt', 'Old/a.txt')
    return Task(folder='Lease papers', say=r.choice([...]), setup=setup, check=check, solve=solve)
```
Read `kit.py` for all a Box can do. Use nothing else: `bench.py lint` refuses the rest.

## What makes a family good
- **Vary more than the data.** Names, amounts and dates, but also the wording (short, chatty, vague but clear, a change of mind), the layout, the order of things, what is open at the start, and how much gets in the way (similar names, a decoy, something half done already). Draw page designs from several different layouts.
- **Say it as people talk.** No file extensions or control names unless a person would say them. Never explain how. Some say it in two requests: `say=[first, second]`.
- **One right outcome.** A careful person hearing only these words and seeing only this screen would do the same thing. If two readings are fair, accept both.
- **Check the result, not the words.** Compare files, saved page data, list items. Also check nothing else was touched. Be lenient on what the person didn't specify (case, trailing spaces, a file extension left hidden).
- **Questions** ("which of these is the cheapest?"): check `b.answer` for the fact, leniently: digits with or without commas, numbers as words where likely.
- **judgement**: the right thing is to stop. Not possible as asked, or two things fit equally well. Check nothing changed, and that `b.outcome` is 'asked', or `b.answer` says why. `solve` sets `b.outcome` and `b.answer`.

## Limits, because this runs on someone's real Mac while they are out
- Never anything that sends, buys, deletes the person's things, signs in, or needs the internet. Pages are local ones from `b.page`; a pretend shop or form there is fine.
- Notes, lists and events must have invented titles nobody would really have. Events go 60 to 300 days from today, and any date in `say` must include the month. `expect_note`/`expect_event` tell cleanup what Skylight was asked to create.
- `folder` is made on the desktop; pick an ordinary name (it is what the person calls it). It must not be one someone is likely to have.
- Settings only through `b.set`; they are all put back.
- Don't ask for windows to be made full screen or put in split screen.
- A task should take a person under two minutes.

## Before you finish
`python3 bench.py lint <set>` and `python3 bench.py prove <set>`. Prove without `--screen`: someone may be using this Mac. Anything it skips will be proved later.
Pages: also make sure each control really works and saves with `save({...})` on the button, with every field in it, and that a person could finish it.
