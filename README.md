# Chamo

macOS menu bar app for speeding through practice quizzes. Press **⇧ ⌘ S** on a question (multiple choice,
select all, fill in the blank or short answer) and Chamo gets the answer from Claude, using your Claude plan. The answer stays hidden until you ask for it.

| Shortcut | Action |
|---|---|
| ⇧ ⌘ S | New question (always starts hidden). Replaces Save As in other apps while Chamo runs |
| ⌘ ⇧ (tap both) | Reveal or hide the answer |
| ⌘ Caps Lock | Open or close the dropdown: the explanation, plus the answer itself for written questions. Caps Lock is switched back off right away |

| Icon | Meaning |
|---|---|
| Eye | Nothing asked yet |
| Faded eye | Thinking |
| Eye with a dot | Answer ready, hidden |
| 1 to 9 | The answer. A = 1, B = 2, and so on. Options without labels are counted from the first |
| Numbers taking turns | Several correct answers ("select all that apply"), in order. The empty tile marks the start of the next round |
| Lines of text | The answer is written; read it with ⌘ Caps Lock |
| Eye with ! | No answer; open the menu to see why |

The menu also has the model choice (Sonnet by default; Haiku uses less of your plan but makes more mistakes), the last image that
was sent, and the timing of the last answer. "Select all that apply" is detected automatically. Up to 9 options.

The whole question has to be visible in the window. If a big table pushes it off screen, zoom out with ⌘ –.

While Chamo runs it turns off the keyboard's Caps Lock delay (macOS ignores taps shorter than 75 ms), so quick presses
count. Quitting puts it back; so does a restart.

## How it works
1. Screenshots the front window (kept in memory only, never saved).
2. Fast on-device OCR finds where the question starts and ends: headers like `Question 3` or Canvas's
   `6 | 0 / 1 point | Multiple Choice`, and the options of neighbouring questions. The window is cropped there, minus
   the browser bar and a menu on the left. It only cuts where another question clearly begins; when unsure it keeps
   more and tells Claude to answer the question nearest the middle. Tables, diagrams and code always come along.
3. The picture goes to a Claude Code process that is already running, and it replies with the option numbers or a written answer.
   The process stays open for that question, so the explanation doesn't need the picture again.

## Prompt injection
The page is untrusted. Claude runs with no tools, MCP servers, skills or settings, in an empty folder, and only
option numbers or plain text are taken from its reply. The text is only shown, never run or typed anywhere. The worst
a malicious page can do is cause a wrong answer.

Claude runs through your Claude Code login with a clean environment (no `ANTHROPIC_API_KEY`), so it uses your plan,
not API credits. Two processes are kept ready (about 128 MB each); each handles one question and is then replaced.

## Build and run
```
./build-app.sh
open build/Chamo.app
```
Allow **Accessibility** (shortcuts) and **Screen Recording** (screenshot) when asked, then choose Relaunch Chamo in the
menu.

The app is signed with `Chamo Local Signing`, a self-signed certificate in your login keychain, so permissions survive
rebuilds. It is only good for signing code on this Mac. If it's missing, the script signs ad-hoc and you have to remove
Chamo from both permission lists and allow it again after each rebuild.

## Tests
```
swift build && .build/debug/ChamoTests                    # finder, shortcuts, replies; never calls Claude
.build/debug/ChamoTests --save <dir>                      # also writes the fake quiz pages
.build/debug/chamocheck <image.png>... [--ask] [--explain] [--save <dir>] [--model haiku]
```
`--ask` calls Claude and prints the timings. The fake pages are named after their correct answer.
