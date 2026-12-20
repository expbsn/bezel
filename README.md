# Bezel

Learn vocabulary while you work. Every few minutes a small black card drops out of your MacBook's notch (or the top of the screen), asks you something, and stays until you answer.

<p align="center">
  <img src="docs/question.png" width="420" alt="A card asking 'la casa' with an Answer field">
  <img src="docs/wrong.png" width="420" alt="A wrong answer crossed out, with the right answer below">
</p>

- **Your decks are plain Markdown files.** Write them in any editor, keep them in Obsidian, share them on GitHub.
- **Quiz or just show.** Type the answer, or just look at both sides as a reminder.
- **Front, back or mixed.** Choose which side you are asked.
- **Missed cards come back soon.** A card you get wrong returns within minutes, then less and less often as you learn it (spaced repetition).
- **Out of your way.** The card never steals your keyboard. It appears, you finish your sentence, then press a shortcut to answer.

## Install

```bash
curl -fsSL https://raw.githubusercontent.com/expbsn/bezel/main/install.sh | bash
```

This downloads the latest release (or builds it from source if there is none, which needs `xcode-select --install`), puts `Bezel.app` into `/Applications` and starts it. Requires macOS 13 or newer.

Or build a DMG to drag into Applications (signed and notarized when a Developer ID certificate is available, see the top of the script):

```bash
make dmg
```

To build it yourself:

```bash
git clone https://github.com/expbsn/bezel.git && cd bezel
make install
```

## Use

| Keys | What happens |
|---|---|
| **ctrl + shift + space** | No card visible: show one now. Card visible: start answering. |
| **enter** | Check your answer. With an empty field: show the answer. |
| **1** / **enter** | After showing the answer: didn't know it / knew it. |
| **cmd + enter** | Your answer was marked wrong but was right (e.g. a synonym). |
| **esc** | Not now. The card is skipped without counting. |

The shortcut can be changed in the menu. (Bezel avoids ctrl + space and ctrl + option + space, which macOS uses to switch the keyboard language.)

You can also click the card instead of pressing the shortcut. In "just show" mode, the shortcut or ↩ closes the card.

Typed answers are forgiving: case, punctuation and accents don't matter much, a small typo counts as right (you'll see the correct spelling), and for answers like `house, home` or `(to) run` either part is accepted.

Everything else lives in the menu bar icon: decks, mode, side, how often cards appear, the shortcut, pause, and today's score.

## Deck format

One `.md` file per deck, or several decks in one file:

```markdown
# Name of the deck

## Question on the front
Answer on the back. It may take several lines.

## Next question
Next answer.

Short cards can also be one line, with spaces around the two colons:
Term :: Explanation
```

- `# Heading` starts a deck. Cards before any `# Heading` belong to a deck named after the file.
- `## Heading` is the front of a card; the lines below it, up to the next heading, are the back.
- `Term :: Explanation` is a one-line card.
- Other text (like an introduction under the deck name) is ignored. **Bold**, *italic* and `code` are shown as such. Front matter (`---`) and code blocks are handled.

See [`examples/`](examples/) for ready-to-use decks.

**Adding decks:** Menu → Decks → *Import Deck…*, drop `.md` files on the app, or put them into the decks folder (Menu → Decks → *Open Decks Folder*, by default `~/Library/Application Support/Bezel/Decks`). You can also point Bezel at any folder, such as a folder in your Obsidian vault. Changes are picked up automatically, and decks can be switched on and off in the menu.

## How cards are chosen

Bezel uses a simple Leitner system. Each card (and, in mixed mode, each direction) sits in a box:

| You… | Then the card comes back in |
|---|---|
| got it wrong | ~2 minutes (Bezel also shows the next card sooner) |
| knew it on first sight | 1 hour |
| knew it again | 10 min → 1 h → 5 h → 1 day → 3 days → 1 week → 3 weeks → 2 months |

Due cards come first, missed cards before everything else; otherwise you get a new card. Bezel waits while you're away from the computer or the screen is locked. Progress is saved in `~/Library/Application Support/Bezel/progress.json`. Editing a card's text resets that card.

## Learning together with Habbit

Habbit (iPhone) has flashcards of its own. With Bezel they become one: Bezel asks Habbit's cards on the Mac, and every answer counts in Habbit, both for the card's schedule and as learning minutes.

It works through iCloud Drive, nothing to set up: when Habbit's folder is there (`iCloud Drive/Habbit/Bezel`), Bezel uses it. The first time, macOS asks whether Bezel may access files in iCloud Drive: allow it. You can switch between Habbit's cards and your own folder in Menu → Decks.

- Habbit writes `cards.json`: every deck and card and when it is due (Habbit's SM-2 schedule).
- Bezel asks only cards that are due and writes one small file per answer into `reviews/`, with the time it took (capped at 90 seconds).
- Habbit applies each answer to its card, books the time as a study session for the city and deletes the file.

Bezel never changes Habbit's data directly and Habbit never edits a file Bezel writes, so the two can't overwrite each other. The format lives in [`HabbitSync.swift`](Sources/BezelCore/HabbitSync.swift).

## Uninstall

```bash
curl -fsSL https://raw.githubusercontent.com/expbsn/bezel/main/uninstall.sh | bash
```

Add `-s -- --purge` to also delete your decks and progress.

## Develop

```bash
swift test          # parser, answer checking, scheduling
make run            # build build/Bezel.app and show a card right away
```

The code is split into `BezelCore` (deck parsing, answer checking, scheduling; no UI) and `Bezel` (the menu bar app, the notch panel in SwiftUI, a Carbon global hotkey that needs no accessibility permission).

Releases are built by GitHub Actions: push a tag like `v0.2.0` and a universal `Bezel.zip` is attached to a new release, which the installer then picks up.

## Ideas

- Import Anki / CSV decks
- Images and audio (pronunciation) on cards
- Per-deck settings (direction, frequency)
- Don't interrupt during screen sharing, video calls or full-screen apps
- Streaks and a small statistics view

## License

MIT
