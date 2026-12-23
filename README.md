# Chum

Chum is a small Markdown notes window for macOS that floats over your other apps. It is written in [Blood](https://github.com/anomalyco/blood) with a little AppKit. Chum is the bloody bait that fishermen throw to sharks, and it is also a friend who hangs around.

![Chum with the notes sidebar, the Markdown and the rendered page side by side](assets/screenshot.png)

Your notes are plain `.md` files in one folder. Chum has no account and no network code.

- **⌃⌥J** shows or hides Chum from any app while it is running.
- **⌘P** switches notes.
- **⌘K** searches every action.

## Install

There is no prebuilt download, so you build Chum yourself. You need an Apple silicon Mac with macOS 15 or later, the Xcode command line tools, and [Blood 0.0.19](https://github.com/anomalyco/blood/releases/tag/v0.0.19).

```sh
git clone https://github.com/xxxoooxoxo/Chum.git
cd Chum
sh bundle.sh /Applications
open /Applications/Chum.app
```

## Preview

Press **⌘R** to see the note rendered, and **⌘R** again to go back to the Markdown. The book icon in the footer does the same.

- **⇧⌘R** switches between the rendered page by itself and the rendered page beside the Markdown. The footer shows which one is on. A narrow window widens to fit both pages and goes back to its old width afterward.
- You can type on the rendered page. The marks around a word, such as `**`, appear while the caret touches them. Tables and rules show their Markdown while the caret is in them. The file stays plain Markdown.
- Focus mode (**⌘D**) works on the rendered page too. It holds the line you're typing on in one place and dims the rest.
- Every empty line you type keeps its space on the rendered page.
- To make a heading, list item or quote plain on the rendered page, press Backspace at its start.
- To open a link on the rendered page, hold **⌘** and click it. Chum opens only web and mail addresses.
- To change the theme, click its name in the footer, or press ⌘K and choose **Preview Theme…**. The themes are Sans, Serif, Mono, Duo, Quattro and GitHub. They follow iA Writer's preview templates and the Mac's light or dark appearance.
- **⌃⌘F** fills the screen in any view. Keep on Top turns itself off for full screen and comes back after.

Chum remembers the view and the theme.

## Vim keys

To turn Vim keys on or off, press **⌘K** and choose **Vim Keys**. They start off. They work in the Markdown, on the rendered page and in focus mode, and Chum remembers the setting.

The cursor is a block in Normal mode and a bar in Insert mode. The footer names the mode. Your ⌘ shortcuts keep working in every mode.

- **Moving.** `h j k l`, `w b e ge` and their capitals, `0 ^ $ g_`, `f F t T ; ,`, `{ } ( ) %`, `gg G`, `H M L` and counts all work. `]]` and `[[` go to the next and last heading.
- **Jumping.** `/ ? n N * #` search with Vim patterns, and matches light up as you type. `⌃O` and `⌃I` go back and forward through your jumps, including jumps to other notes. `⌃6` goes to the last note. `m` sets a mark, and marks `A` to `Z` work from any note. `g;` goes to your last change.
- **Scrolling.** `⌃D ⌃U ⌃F ⌃B ⌃E ⌃Y` and `zt zz zb`.
- **Editing.** Operators, text objects, Visual and Visual Line modes, registers, macros, `.`, `u` and `⌃R` work. So do `:s`, `:g` with `d` or `s`, `:d`, `:m`, `:t`, `:normal`, `:noh`, `:w` and `:q`.
- **Links and spelling.** `gx` opens the link under the cursor. `]s` goes to the next misspelling, and `z=` offers fixes.

Some keys do something different from plain Vim, to suit notes:

- `j` and `k` without a count move by visible row. With a count, they move by line.
- Searches ignore case unless the pattern has a capital letter.
- Yanked text stays in Vim's registers. Use `"+y` and `"+p`, or ⌘C and ⌘V, for the Mac clipboard.
- `o` under a list item starts the next item.
- Escape never hides Chum. Use `:q`, `ZZ` or ⌃⌥J.
- A new note opens in Insert mode. Other notes open in Normal mode, where you left them.
- An attachment is one stop for the cursor, and `dd` takes it out.

Chum does not have Visual Block mode, folds, windows, `gq`, `=` or `it`.

## Notes sidebar

Press **⌃⌘S**, or click the sidebar button in the footer, to list your notes beside the open one. Click a note to open it.

- The open note is highlighted. Pinned notes come first and show the key that opens them. The rest run from newest to oldest.
- The window widens to its left to make room, so the note stays where it is. In full screen, the note narrows instead.
- The sidebar works in every view. With **Fit Window to Note** on, a short note's window stays tall enough to show several notes.

Chum remembers whether the sidebar is open.

## Window height

The window grows and shrinks with the note. To give it more height, drag its edge or use a window manager. The note is laid out again as you drag. It keeps at least that height, and still grows when the note needs more room. If you make the window shorter than the note, it keeps that height and scrolls. To go back to following the note, press ⌘K and choose **Fit Window to Note**.

## Swab text from other apps

Select text in any app and double-tap the left **Shift** key. Chum swabs the text into a note called Bucket, as a task, without leaving the app you are in. Double-tap the right **Shift** key to show or hide Chum.

Swabbing is off until you turn it on. Press ⌘K, choose **Double-Tap Shift to Swab and Show**, and allow Chum under **Accessibility** in System Settings.

- While swabbing is on, macOS tells Chum about key presses and clicks. Chum uses them only to recognize a double tap, and does not store them.
- Some apps do not share their selection. For those, Chum copies the text and then puts your clipboard back.
- While the Copper notes app is open, Chum ignores the double taps, because Copper uses the same ones.

## Images and files

- Click the paperclip or press **⇧⌘A** to choose one or more files. You can also drop files into the note or paste a copied image, PDF or Finder selection with **⌘V**.
- Click a file to select it. Press **Space** or **Return**, or double-click the file, to preview it in a dialog on the note. Escape, Space, Return or **Done** closes the dialog.
- Right-click for **Show in Finder**, **Copy File**, **Copy Markdown Link** or **Remove from Note**. With a file selected, ⌘K also offers preview, reveal, copy file and removal.
- **⌘Z** undoes a whole import at once. Backspace immediately after a file selects it first. Backspace on a selected file removes the link.

## Where the files go

By default, notes live in `~/Chum` and the original attachment bytes are copied into `~/Chum/Attachments`. The `CHUM_DIR` environment variable changes the notes folder. Move or back up the entire folder together.

Chum writes an ordinary relative Markdown link on its own line. The label keeps the original filename. The path uses a filename safe for Markdown, with a number added to avoid overwriting another file.

```markdown
![Coast at dusk.jpg](Attachments/Coast-at-dusk.jpg)
[Trip plan.pdf](Attachments/Trip-plan.pdf)
```

Chum displays standalone links into this folder as previews. Links inside code fences are left as code. Chum does not fetch web images. Folders and symlinks are skipped. Unsupported file formats can still be attached as documents. Closing a preview, undoing an import, removing a link or trashing a note keeps the stored copy intact for undo, recovery and other notes. Delete an unused copy in Finder only when you no longer need it.

## Verification

Use Blood 0.0.19 on an Apple silicon Mac. Run `blood test` for the entire suite and `blood check` for the application entry point. The headless tests use temporary notes. Set `CHUM_SHOTS` to an existing directory for rendered window snapshots. Set `CHUM_TEST_PHOTO` to an existing local image to exercise a larger input.

```sh
blood test
blood test --tag seeded --seeds 1000
blood test --release --skip-tag seeded
blood test --asan -k 'local imports' -k 'leaving during' -k 'file moved' -k '300 images'
blood check
blood lint
```

`tests/vim_cases.txt` holds 7,698 short Vim sessions and what Neovim 0.12.7 did with each one. `blood test` replays them through Chum. To compare Chum with your own copy of Neovim, run `tests/vim.py`. It can try every motion on every text of up to five characters, or any number of random sessions.

```sh
python3 tests/vim.py small 5
python3 tests/vim.py random 200000 7
```

`tests/monitor.m` checks that dragging the window to another monitor isn't mistaken for dragging its edge. It needs no second monitor. Build it and run it from this folder:

```sh
clang -fobjc-arc -framework AppKit -framework ApplicationServices -framework Metal -framework QuartzCore tests/monitor.m -o /tmp/chum-monitor && /tmp/chum-monitor
```

`tests/drive.swift` exercises the live app. It uses real mouse and keyboard input and temporarily replaces the clipboard. Use a separate idle test Mac with permission to post input. The driver checks the app PID, executable location, foreground application, mouse target and test-note marker.

Run it from a fresh `/tmp/chum-check.XXXXXXXX` directory containing a copy of `Chum.app` and `drive.swift`. Give the test process its own home and preferences directory, in a folder named `home` beside the app. Point `CHUM_DIR` at a subdirectory named `notes-package` with a single `a.md` containing `# Quick trip` and a trailing newline. The driver creates its own fixtures. With the test app in front, run `CHUM_REMOTE_TEST=1 swift drive.swift "$pid" notes-package "$phase"` for each phase in order.

1. `views`, `basic`, `picker`, `drag`, `rawdrag`, `menu`, `imports`, `formats`, `copy`, `quit`
2. Relaunch the same copy with the same test directory and the new PID, then run `reopen` and `quit`.

Run `resizing` by itself from a fresh directory, because it changes the note. It drags the window edge and sizes the window from outside. Run `edges` the same way. It checks the window while each edge is still held. Run `vim` by itself from a fresh directory too. It turns Vim keys on and types with the real keyboard.

For the portability checks, start with a fresh `notes-portable` directory containing the same test marker. Put a sample PNG in `fixtures/Screen Shot 14.51.png`. Run `portable` and `quit`, then move `notes-portable` to `notes-moved folder` and move `fixtures` out of the way. Relaunch with `CHUM_DIR` set to the new location and run `moved` and `quit` with the new PID. This checks that both notes still preview files after the original paths stop existing.

## License

Chum is under the [MIT License](LICENSE).

The fonts in `assets/fonts` are iA Writer Duo, Mono and Quattro, and IBM Plex Sans and Serif. They have their own license, the [SIL Open Font License](assets/fonts/LICENSE.md).
