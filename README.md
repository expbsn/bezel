<p align="center">
  <img src="docs/icon.png" width="112" height="112" alt="Bezel app icon">
</p>

<h1 align="center">Bezel</h1>

<p align="center">
  <strong>Learn while you work.</strong><br>
  Flashcards that drop out of your MacBook's notch, ask you one thing, and get out of the way.
</p>

<p align="center">
  <a href="https://github.com/expbsn/bezel/releases/latest"><img src="https://img.shields.io/github/v/release/expbsn/bezel?label=download&color=4c5fd7" alt="Latest release"></a>
  <img src="https://img.shields.io/badge/macOS-13%2B-4c5fd7" alt="macOS 13 or newer">
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-MIT-4c5fd7" alt="MIT license"></a>
</p>

<p align="center">
  <img src="docs/hero.webp" width="780" alt="A black card drops out of the notch over a document, asks 今週, the answer 'this week' is typed and checked; a second card asks 猫 and the wrong answer 'dog' is crossed out next to 'cat'">
</p>

<p align="center">
  <a href="#install"><strong>Install</strong></a> ·
  <a href="#deck-format">Deck format</a> ·
  <a href="#learning-together-with-habbit">Habbit for iPhone</a>
</p>

<br>

Vocabulary sticks when you see it often, not when you sit down for an hour once a week. Bezel turns the moments you already spend at your Mac into practice: every few minutes a small black card asks one question, waits until you answer, and disappears again. Ten seconds each, and by the end of the day you have gone through a deck without ever opening it.

<table>
  <tr>
    <td width="33%" valign="top">
      <strong>Never in your way</strong><br>
      The card doesn't take your keyboard. Finish your sentence, then press <kbd>ctrl</kbd> <kbd>shift</kbd> <kbd>space</kbd> to answer, or <kbd>esc</kbd> for later.
    </td>
    <td width="33%" valign="top">
      <strong>Missed cards come back</strong><br>
      Got one wrong? It returns within minutes, then less and less often as you learn it: spaced repetition without thinking about it.
    </td>
    <td width="33%" valign="top">
      <strong>Forgiving answers</strong><br>
      Case, accents and a small typo don't count against you, and for <code>house, home</code> either word is right.
    </td>
  </tr>
  <tr>
    <td valign="top">
      <strong>Decks are Markdown</strong><br>
      One <code>.md</code> file per deck. Write them in any editor, keep them in Obsidian, share them on GitHub.
    </td>
    <td valign="top">
      <strong>Quiz or just look</strong><br>
      Type the answer, or just see both sides as a reminder. Front, back or mixed.
    </td>
    <td valign="top">
      <strong>Counts in Habbit</strong><br>
      With <a href="#learning-together-with-habbit">Habbit</a> on your iPhone, the Mac and the phone share one schedule, and your minutes count for your city.
    </td>
  </tr>
</table>

## Install

```bash
curl -fsSL https://raw.githubusercontent.com/expbsn/bezel/main/install.sh | bash
```

That's it: the script downloads the latest release, puts `Bezel.app` into `/Applications` and starts it. Bezel lives in the menu bar and opens at login. Requires macOS 13 or newer; a sample deck is included so you see a card within a minute or two.

<details>
<summary>Other ways to install</summary>

Download `Bezel.zip` from the [latest release](https://github.com/expbsn/bezel/releases/latest) and move the app to Applications.

Build a DMG (signed and notarized when a Developer ID certificate is available, see the top of the script):

```bash
make dmg
```

Or build from source (needs `xcode-select --install`):

```bash
git clone https://github.com/expbsn/bezel.git && cd bezel
make install
```

</details>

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

Japanese answers can be typed in kanji, kana or romaji: for `着(つ)く` (furigana in brackets), `着く`, `つく`, `ツク`, `tsuku` and `tuku` all count.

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

- Habbit writes `cards.json`: every deck and card and when it is due (Habbit's SM-2 schedule: a new card has to be known twice, ten minutes apart, then it comes back after 1, 2, 4 and 10 days and so on).
- Bezel asks the cards that are due. When nothing is due, it practises your weakest cards (shortest interval, most mistakes), each at most once in 12 hours; knowing one of them early leaves its schedule alone. Every answer becomes one small file in `reviews/`, with the time it took (capped at 90 seconds).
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
./scripts/make-hero.sh   # re-render the animation at the top of this page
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
