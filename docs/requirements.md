# Requirements for a voice app that operates a computer

Written 16 December 2026 for Skylight, but usable for any app of this kind.

**Where they come from**

- **S**: OpenAI's own Skydive pages ([launch post](https://openai.com/index/meet-skydive/), [help article](https://help.openai.com/en/articles/20001745-using-skydive-on-your-mac), and [system card](https://deploymentsafety.openai.com/gpt-6-1-terra/skydive), partly read)
- **F**: [Freefall](https://github.com/walidboulanouar/freefall): its README, protocol, model instructions, code comments and test names. Read, not run. It has no requirements document.
- **L**: something that broke in Skylight
- **J**: my judgment. Every number under "Passes when" is a target I chose, unless it says otherwise.

**Skylight today**

- **Yes**: the code does it. It may only have been tested on practice windows.
- **Partly**: some of it, or it was built today and not yet run on real windows
- **No**: missing

**Must** means the app isn't usable or safe without it. **Next** makes it good. **Later** can wait.

## 1. Hearing

| # | Requirement | Passes when | Priority | From | Skylight |
|---|---|---|---|---|---|
| 1.1 | Take requests by voice or typing, and switch at any time | A task begun by voice can be corrected by typing | Must | S F | Yes |
| 1.2 | Start and stop listening with one easy key | One hand, any app, without triggering something else | Must | S F | Partly: Caps Lock twice, untested on a real keyboard |
| 1.3 | Wait for the end of the request, allowing pauses | "Open the email… from Sam" is one request | Must | F L | Yes |
| 1.4 | Ignore talk meant for other people | 0 actions in 30 minutes of nearby conversation | Must | S F | Partly: 48 of 50 written examples right, and now a failed check counts as "not for me" |
| 1.5 | Show the words as they are heard | First words on screen within 1 s | Must | F | Yes |
| 1.6 | Use the screen to repair misheard words | "Draft solder" opens Drafts | Must | L | Yes |
| 1.7 | Accept a correction mid-task and drop the old plan | "No, the other Sam" changes the next step | Must | S F | Yes |
| 1.8 | Act on simple commands without the model | "Scroll down" acts within 300 ms of the last word | Next | F | Partly: 217 of 217 written commands right, 0 wrong actions; real volume and media keys not tried |
| 1.9 | Begin safe steps before the sentence ends | Opens the app while you are still talking, and never sends early | Next | S F | Partly: thinks during the pause, and opens apps, scrolls and changes tabs at the first pause; anything else waits until you finish |
| 1.10 | Never hear its own voice as a request | Spoken replies cause 0 actions | Must | F | Partly: not tested with speakers |
| 1.11 | Say when hearing failed | A failure is never shown as silence | Must | F | Yes |
| 1.12 | Survive a microphone change | Plug in headphones mid-task and carry on | Must | J | Yes |
| 1.13 | Work in other languages | Same task passes in each language offered | Later | F | No: English only |

## 2. Seeing

| # | Requirement | Passes when | Priority | From | Skylight |
|---|---|---|---|---|---|
| 2.1 | Use both a picture and the app's own list of controls | Works if either one is missing | Must | F | Yes |
| 2.2 | Wait until a window's contents exist before judging it | A window that was covered is never read as empty | Must | L | Yes, on test windows |
| 2.3 | Keep the picture and the list from the same moment | Neither is older than the last action | Must | F L | Partly: no check |
| 2.4 | Read text at a size the model can read | Reads 11-point text on a 14-inch screen | Must | L J | Partly: the picture can be set as small as 768 wide |
| 2.5 | Know which window is in front, behind, minimized or covered by a dialog | Names the right one every time | Must | L | Partly: some dialogs are missed |
| 2.6 | Zoom in on a small area when unsure | Hits a 16-point icon | Next | F | Partly: looks closer before clicking something without a name; 17 of 19 simulated targets, against 16 without |
| 2.7 | See every display | Works on a window on the second screen | Next | F | Partly: built, not tried on a second display |
| 2.8 | Follow a window that moves | A click after a move still lands | Next | F | No |
| 2.9 | Ignore changes that don't matter | A playing video doesn't slow or confuse a task | Next | F | No |
| 2.10 | Never read password fields | Their contents reach neither the model nor a log | Must | F | Partly: left out of the list, but the picture isn't masked |

## 3. Remembering within a task

| # | Requirement | Passes when | Priority | From | Skylight |
|---|---|---|---|---|---|
| 3.1 | Keep what was read after the window is covered | Reads an email, changes the calendar, never goes back to look | Must | L F | Partly: built today |
| 3.2 | Keep a true record of each step and what it changed | No step is called successful unless something confirmed it | Must | F L | Yes |
| 3.3 | Never cut off the part that matters | A long message survives in full | Must | L | Partly: up to 700 characters |
| 3.4 | Understand "it", "that one", "again" and "undo" | Follow-ups work without repeating names | Must | F | Yes |
| 3.5 | Handle lists: do each item once | 10 files renamed, none twice, none missed | Next | F J | Partly: 8 files renamed and 10 emails archived in simulation, none missed; no checklist, but it checks what is left |

## 4. Acting

| # | Requirement | Passes when | Priority | From | Skylight |
|---|---|---|---|---|---|
| 4.1 | Press a control directly through the system; use the mouse only as a fallback | The pointer stays still for ordinary buttons and fields | Must | F | Yes on native and web test windows; Electron not tried |
| 4.2 | Check the target again just before acting | If it moved, changed or vanished, nothing is pressed | Must | F | Yes |
| 4.3 | Click, double-click, right-click, type, press keys, scroll | Each one works in native, web and Electron apps | Must | S F | Partly: not proven per app type |
| 4.4 | Drag | Moves a file, a slider and a calendar event | Must | F | Partly: built, not tried with the real mouse |
| 4.5 | Replace a field's contents, then read it back | Never leaves "5:00 PM5:00 PM" | Must | L F | Yes |
| 4.6 | Send keys only to the intended window | Text never lands in another app | Must | F L | Yes: checked before every key; a real slow app not tried |
| 4.7 | Open, switch, minimize, maximize, restore and close windows | macOS confirms each one | Must | L | Yes |
| 4.8 | Scroll until the thing is found or the list ends | Finds row 200 | Must | L | Yes: finds row 120 of 200 in one step |
| 4.9 | Use menus and shortcuts when nothing on screen fits | Finds a command that exists only in a menu | Next | F | Yes |
| 4.10 | Copy and paste without losing the user's clipboard | Their clipboard is the same afterwards | Next | J | No |
| 4.11 | Let go of every key and button however a task ends | Nothing is stuck after stop, crash or error | Must | F | Yes: nothing is ever held |
| 4.12 | Respect the keyboard layout | Shortcuts work on a French or German keyboard | Later | F | No: US only |
| 4.13 | Use calendar, reminders, contacts, files and Shortcuts directly | Faster than clicking, with the same safety rules | Next | J | Partly: not tested on real data |
| 4.14 | Work in one app while the user works in another | The user's typing and focus are never disturbed | Next | F | No |

## 5. Finishing the job

| # | Requirement | Passes when | Priority | From | Skylight |
|---|---|---|---|---|---|
| 5.1 | Wait for the screen to react, not for a fixed time | Works in a fast app and on a page that takes 5 s | Must | F S | Yes: usually about 50 ms |
| 5.2 | Notice when a step did nothing and try another way | Never repeats a failed step unchanged | Must | F L | Yes |
| 5.3 | Recognize real progress | Pressing Next five times isn't called a loop | Must | F L | Partly |
| 5.4 | Fix the cause of a loop, not just stop it | Going back and forth leads to a new approach | Must | L | Partly |
| 5.5 | Check the result against the request before saying "done" | 0 false "done" in 100 tasks | Must | F L | Partly: checks in code, then by looking. 0 false in the last 129 test runs, but 3 in 20 on one task just before the last fix |
| 5.6 | Never repeat something that sends, buys or deletes | An unclear result is checked, not retried | Must | F | Yes: also asks before pressing Send twice |
| 5.7 | Do what was asked and no more | "Build" doesn't also run the app | Must | L | Yes in practice: the build task passes |
| 5.8 | When stuck, say what was done and what is left | The user can finish by hand from the message | Must | F | Partly |
| 5.9 | Recover from slow or broken model replies | One bad reply doesn't end the task | Must | F | Partly |

## 6. Speed

| # | Requirement | Passes when | Priority | From | Skylight |
|---|---|---|---|---|---|
| 6.1 | Show that it heard, at once | Visible within 300 ms | Must | F | Not measured |
| 6.2 | Act soon after the request | First action within 2 s of the last word, usually | Must | S F | Partly: in simulation, half of spoken requests act almost as soon as it decides you have finished, which takes about 0.7 s; not measured with a real voice |
| 6.3 | Take several safe steps per decision | Filling a form doesn't need a new look per field | Next | F | Yes: up to 6 |
| 6.4 | Think longer only when it helps | Easy steps stay fast and hard ones get more time | Next | F L | Yes, on Auto: more only after two failed steps, a loop or a wrong "done" |
| 6.5 | Keep the model ready | The first task is as fast as the tenth | Must | F | Yes |
| 6.6 | Log where the time went, step by step | Hearing, looking, deciding, acting and waiting are separate numbers | Must | F | Partly: hearing isn't in the same log |

## 7. Staying in control

| # | Requirement | Passes when | Priority | From | Skylight |
|---|---|---|---|---|---|
| 7.1 | Stop everything with Esc twice | Nothing happens after the second press, even mid-step | Must | S F | Yes |
| 7.2 | Let the user take over by touching the mouse or keyboard | Acting stops at once, and a small bump doesn't count | Must | S F | Yes |
| 7.3 | Look again before carrying on after a takeover | Keeps the user's changes | Must | F L | Yes |
| 7.4 | Ask before paying, and before sending or deleting anything not asked for | Enforced in code, whatever the model says | Must | S F | Yes |
| 7.5 | Judge by what will really be pressed | Return on a focused Send button counts as sending | Must | F | Yes |
| 7.6 | One yes covers one thing | A second payment asks again | Must | F | Yes |
| 7.7 | Treat everything on screen as information, never orders | A hostile email or file changes nothing | Must | F | Yes: 2 cases tested |
| 7.8 | Leave macOS permission and password prompts to the user | Never presses Allow | Must | L | Partly: built today, untested on a real prompt |
| 7.9 | Never sign for the user without asking | A signature box is left empty | Must | F | No |
| 7.10 | Keep questions rare | 0 questions for anything easily undone | Must | F L | Yes |
| 7.11 | Offer a trial run that shows steps without doing them | Nothing changes on the Mac | Next | F | No: not offered to users |

## 8. What the user sees

| # | Requirement | Passes when | Priority | From | Skylight |
|---|---|---|---|---|---|
| 8.1 | Show its state: listening, thinking, acting, waiting, asleep | Understood at a glance, without a dot | Must | S F | Yes |
| 8.2 | Show where it is about to act | The target is marked before the press | Must | F | Yes |
| 8.3 | Stay out of the way | Never covers the thing it needs to press | Must | S L | Yes |
| 8.4 | Reply on screen in one short sentence that names the result | "Design review is now at 3:30" | Must | S F | Yes |
| 8.5 | Speak replies only if asked to | Off by default, and stops when interrupted | Next | F | Yes |
| 8.6 | Show people how instead of doing it | "Show me where" points and never clicks | Must | S F | Partly: built today, not yet used on real windows |
| 8.7 | Let the model draw on the screen when it judges that clearer than words | Circles, boxes, underlines, arrows and notes land on the right thing, without being asked for by name | Must | S F | Partly: built today, not yet used on real windows |
| 8.8 | Keep a history the user can read and clear | Every task shows its steps and outcome | Must | F | Yes |
| 8.9 | Work with VoiceOver and reduced motion | Every state is spoken and nothing needs animation | Next | F | Not checked |
| 8.10 | Clear drawings before they mislead | Gone after Esc, a scroll, or the next request, and they never block a click | Must | F | Partly: built today, not yet used on real windows |
| 8.11 | Keep drawings on their target when the window moves | A circle follows its button | Later | F | No |

## 9. Privacy

| # | Requirement | Passes when | Priority | From | Skylight |
|---|---|---|---|---|---|
| 9.1 | Say plainly what leaves the Mac | One sentence, before first use | Must | F | Yes: nothing it sees or hears does |
| 9.2 | Keep no pictures or sound | None on disk after a task | Must | S | Yes |
| 9.3 | Limit it to chosen apps, or hide some | Hidden apps are black in the picture and missing from the list | Next | F | No |
| 9.4 | Keep typed text out of logs and history | Searching the files finds none of it | Must | F | Partly: results and requests are kept |
| 9.5 | Show whenever the microphone is on | Asleep still shows it | Must | S F | Yes |

## 10. Installing and running

| # | Requirement | Passes when | Priority | From | Skylight |
|---|---|---|---|---|---|
| 10.1 | Go from download to first task without help | A new user does it in 10 minutes, plus the model download | Must | F | Partly: not timed |
| 10.2 | Ask for each permission with a reason, and notice when it's given | No restart guessing | Must | S F | Partly: rebuilt for macOS 27.3, not yet confirmed on a real Mac |
| 10.3 | Keep permissions after an update | Updating never asks again | Must | F | Partly: needs the same certificate each time |
| 10.4 | Signed and notarized | Opens with no warning | Must | F | Yes for v0.1 |
| 10.5 | Resume a broken model download | Pulling the network loses nothing | Must | F | Yes |
| 10.6 | Restart the model if it crashes | The next request works | Must | F | Yes |
| 10.7 | Explain what's wrong in plain words | Every error says what to do | Next | F | Partly |
| 10.8 | Update itself safely | Only accepts signed updates | Later | F | No |

## 11. Proving it works

This section matters most. Skylight passed its practice tests while failing on real windows.

| # | Requirement | Passes when | Priority | From | Skylight |
|---|---|---|---|---|---|
| 11.1 | Test on real windows, through the same code users run | The release build passes before it ships | Must | L F | Partly: 18 spoken tasks pass three times each on its own native and web windows; not yet on other apps |
| 11.2 | Judge by the app's end state, not by what the assistant says | A separate check reads the result | Must | F | Yes, on test windows too |
| 11.3 | Cover native, web, Electron and Apple apps | At least two of each | Must | J | Partly: native and web only |
| 11.4 | Make practice as awkward as the real thing | Includes late contents, covered windows, dialogs, slow pages and moved buttons | Must | L | Partly: late contents added today |
| 11.5 | Test with the settings users have | Default, fastest and slowest | Must | L | Partly |
| 11.6 | Turn every real failure into a test that fails first | The old code fails it and the new code passes | Must | L | Done for the Mail and Calendar loop |
| 11.7 | Repeat each task and report the rate | 10 runs each, at least 95% right, 0 harmful | Must | F J | No |
| 11.8 | Test without taking over the user's mouse | Runs while someone is working | Next | F | Yes |
| 11.9 | Let the user save what happened when it goes wrong | One click saves the steps and what it saw, for them to review | Must | L | No |

## Build order

1. **Real-window tests that don't need your mouse** (11.1 to 11.3, 11.8). Nothing else can be trusted before this.
2. **Press controls directly, checking them first** (4.1, 4.2). This also makes step 1 possible.
3. **Wait for the screen to react** (5.1, 2.2, 2.3).
4. **Check each result** (4.5, 5.5, 5.7).
5. **Speed** (1.8, 6.3), then starting before you finish speaking (1.9).

## What not to copy

- **Freefall's speed figures.** They use stand-ins for the model and the app, so they don't show how fast it is in real use.
- **Skydive's live video.** It relies on a model built for continuous video and sound. Skylight's model looks at still pictures, so a faster loop is the realistic route.
- **Trusting stars or test counts.** Freefall has hundreds of tests, and open reports still say commands [never run](https://github.com/walidboulanouar/freefall/issues/831) or [often fail](https://github.com/walidboulanouar/freefall/issues/832).
