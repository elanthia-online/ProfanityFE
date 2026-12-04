# ProfanityFE

A curses-based terminal frontend for [DragonRealms](https://www.play.net/dr/) and [GemStone IV](https://www.play.net/gs4/), connecting through a local game proxy such as [Lich](https://github.com/elanthia-online/lich-5).

## Features

- Multi-window layouts (story, combat, death, thoughts, room, spells, etc.)
- Color highlighting with configurable regex patterns
- Countdown timers for roundtime/casttime/stun
- Progress bars for health, mana, stamina, stance, encumbrance
- Clickable in-game links (directions, objects, players)
- Tabbed text windows with per-tab activity indicators
- Dedicated room window with creature highlighting
- Experience tracking window
- Active spell display with duration sorting
- Gag patterns for filtering unwanted text
- Emacs-style kill ring and command history
- Mouse scroll wheel support
- Macro engine with key bindings

## Quick Start

```bash
git clone https://github.com/elanthia-online/ProfanityFE.git
cd ProfanityFE
bundle install
ruby profanity.rb --port=8000 --char=YourCharacter
```

## Documentation

See the **[User Guide](USER_GUIDE.md)** for full documentation including settings XML reference, layout configuration, key bindings, and troubleshooting.

## Dependencies

- Ruby 4.0.5 or later (4.0.10 recommended). Ruby 4.0.0 to 4.0.9 have security bugs in regular expressions and strings that Ruby fixed on 2026-11-18, and the client warns at startup when it runs on one of them.
- Gems to run the client:
  - [curses](https://rubygems.org/gems/curses) (~> 1.4)
  - [rexml](https://rubygems.org/gems/rexml) (~> 3.4)
- Gems for development (the `test` group):
  - [rspec](https://rubygems.org/gems/rspec) (~> 3.13): the test suite; a run that prints anything to stderr fails (capture output a spec expects with `output(...).to_stderr`)
  - [rubocop](https://rubygems.org/gems/rubocop) (1.92.1, pinned in the `Gemfile`): style checks
  - [yard](https://rubygems.org/gems/yard) (~> 0.9): API documentation; CI fails on YARD warnings, on any undocumented object (private methods included), and on YARD tags that don't match the code (see below)

Install all dependencies with `bundle install`, or only the ones needed to run the client with `bundle config set --local without test && bundle install`.

To run the YARD checks CI runs:

```bash
bundle exec yard doc --private --fail-on-warning --no-save --no-stats --output-dir /tmp/yard
bundle exec yard stats --private --list-undoc --no-save  # must not list "Undocumented Objects:"
bundle exec ruby script/check_yard_tags.rb
```

`script/check_yard_tags.rb` checks every method in the files listed in `.yardopts`: a typed `@param` for each parameter and none for a parameter it doesn't have, a `@return`, a `@yield` or `@yieldparam` if it yields, and a `@raise` if it raises. It prints each gap as `file:line Path: gap` and exits 1 if there is any. Pass file names to check only those files, or `--self-test` to check the checker.

## Terminal

Run with `TERM=xterm-256color`, or `tmux-256color` from a current ncurses terminfo (e.g. ncurses 6.x on Linux). Ctrl and Alt combinations with arrows, Delete or Page Up/Down need terminfo support: under `screen-256color`, or macOS's `tmux-256color`, Alt+PageUp/PageDown type characters into the command line instead.

- GNU Screen: `term xterm-256color` in `.screenrc`
- tmux: `set -g default-terminal "tmux-256color"` in `.tmux.conf`, with a terminfo that has the extended keys (`infocmp -x tmux-256color | grep kNXT3` prints a match)

See [Modifier combinations](USER_GUIDE.md#available-key-names) in the User Guide.

## Contributing

The [Elanthia Online contributing guide](https://github.com/elanthia-online/.github/blob/main/CONTRIBUTING.md) covers forks and pull requests, branch protection, the checks to run before pushing, the shared RuboCop rules and gem versions. In addition, for ProfanityFE:

- **Pull request titles:** PRs are squash-merged, so the title becomes the commit title and must be a [conventional commit](https://www.conventionalcommits.org/): `type(scope)?!?: description`, with type one of `feat`, `fix`, `perf`, `refactor`, `docs`, `style`, `test`, `build`, `ci`, `chore` or `revert`, an optional lowercase scope, and `!` for a breaking change. CI's `pr-title` job (part of `ci-gate`) checks it; re-run that job after editing a title.
- **Releases:** [Release Please](https://github.com/googleapis/release-please) keeps a release PR open on `main` with the next version and its [CHANGELOG](CHANGELOG.md) entry, built from the titles merged since the last release. `feat` raises the minor version, `!` the major, and `fix`, `perf`, `refactor`, `docs` and `revert` the patch; `build`, `ci`, `chore`, `style` and `test` alone don't start a release. Merging the release PR bumps `lib/version.rb` and the User Guide's version line, tags `vX.Y.Z` on the merge commit and publishes the GitHub release. Release tags never move.

## License

Licensed under the GNU General Public License v2.0. See [profanity.rb](profanity.rb) header for details.
