---
name: user-writing
description: How to write text that NullPlayer's users read - CHANGELOG.md, README.md and release notes. Read it before adding or editing any of them, and do its self-edit before committing.
---

# User Writing

The reader uses NullPlayer and has never seen the code. They want to know what they can do now, or
what stopped being broken. Write the way you would tell a friend who uses the app.

## Changelog entries

- **One short sentence**, 160 characters at most, on one line. A second sentence only to say where to find it.
- **Start with the result**: what the user can do or see now.
- **Leave out** lists of skins, before-and-after, how it works, and detail the issue already has. Name a
  skin only when the fix is about that skin alone.
- **End with the issue number**, `(#1234)`. If an entry already covers your change, add your number to it.
- **New features** open with a bold name. Fixes have no bold lead.
- Skin entries go under their family's `####` heading.

| Instead of | Write |
|---|---|
| **The skin you pick last stays.** Picking one while another was still being added or removed could bring back the wrong skin at the next launch, or the built-in player at once. In Audion, Sonique, AIMP, Plexamp and Windows Media Player skins | The skin you pick last is the one you get, even if you switch quickly |
| **AIMP skins:** the time left has its minus sign, as in `-00:50`, in the 90 or so skins that show it and have room for it | Time remaining shows its minus sign |

Too short is a fault too: "Various AIMP improvements" tells nobody anything.

## README

- One line per feature: what it does for the user. Steps, options and limits go in the section or doc it links to.
- Edit the line that already covers the feature before adding another.
- Keep requirements (`yt-dlp`, a macOS version), legal statements and credits exactly as they are.

## Self-edit, before every commit

Read the finished text again as a user who has never seen the change, and fix what you find:

1. **Would they care?** Cut whatever only a developer would miss.
2. **Would they understand it?** Replace internal names and jargon with what is on screen.
3. **Does it sound like a person?** Say it aloud. Watch for:
   - "not just X, but Y", and a closing line that repeats the point
   - three items where one says it
   - dashes or "where it was..." clauses stringing facts together
   - sales words: seamless, powerful, robust, enhanced
   - "serves as" or "features" where "is" or "has" will do
   - bold on every other phrase
4. **Is it still true?** Cutting must not change a claim, a number, a limit, a menu name or a shortcut.

If the `humanizer` skill is installed, run it on the text too; where they differ, this file wins.

For the changelog, then run `scripts/check_changelog.py`. It checks length, line wraps and issue numbers.
It can't judge tone, so passing it doesn't replace the self-edit.

The third step draws on [humanizer](https://github.com/blader/humanizer) (MIT, Siqi Chen).
