# Chamo

macOS menu bar app for speeding through practice quizzes. Press **⇧ ⌘ S** on a question (multiple choice,
select all, fill in the blank or short answer) and Chamo gets the answer from Claude, using your Claude plan. The answer stays hidden until you ask for it.

| Shortcut | Action |
|---|---|
| ⇧ ⌘ S | New question (always starts hidden). Replaces Save As in other apps while Chamo runs |
| ⌘ ` | Context pictures: start collecting, then press again to send them all as one question. Replaces switching between an app's windows while Chamo runs |
| ⇧ ⌘ R | Circle a context picture: press it, draw around what you want with the mouse (no clicking), done when the loop closes (a faint gray box shows for a moment). Press again to finish early, Escape to cancel. Replaces the browser's full reload **only while Chamo runs** |
| ⌘ ⇧ (tap both) | Reveal or hide the answer |
| ⌘ Caps Lock (hold both) | Shows the dropdown while held: the explanation, plus the answer itself for written questions. Let go of either key to hide it |

| Icon | Meaning |
|---|---|
| Eye | Nothing asked yet |
| Faded eye | Thinking |
| Eye with a dot | Answer ready, hidden |
| 1 to 9 | The answer. A = 1, B = 2, and so on. Options without labels are counted from the first |
| Numbers taking turns | Several correct answers ("select all that apply"), in order. The empty tile marks the start of the next round |
| Lines of text | The answer is written; hold ⌘ Caps Lock to read it |
| Camera frame with + or 1 to 5 | Collecting context pictures; the number is how many you have |
| Eye with ! | No answer; open the menu to see why |

The menu also has the model choice (Sonnet by default; Haiku uses less of your plan but makes more mistakes), the last image that
was sent, and the timing of the last answer. "Select all that apply" is detected automatically. Up to 9 options.

The whole question has to be visible in the window. If it isn't, zoom out with ⌘ – or use context pictures:

1. Press ⌘ `.
2. Press ⇧ ⌘ S for each part, up to 5: the tables, then the question. You can scroll or switch windows in between.
3. Press ⌘ ` again to send them. With no pictures taken, this cancels instead.

Instead of ⇧ ⌘ S you can press ⇧ ⌘ R and circle just the part you want, anywhere on the screen. The picture is of the moment you
pressed it, so scroll first. If you weren't collecting yet, this starts it.

Scroll your question to the top for its picture. If one question runs over two pictures, Chamo answers that one; otherwise it answers
the first question that starts in the last picture. For dropdown blanks, take one picture with the dropdown open so Claude sees the choices.

If a question needs something that isn't in the picture, Chamo shows "!" and says what is missing instead of guessing.

To keep the dropdown open, for example to copy from it, choose Keep Explanation Open in the menu. Pressing and letting
go of ⌘ Caps Lock closes it.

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
