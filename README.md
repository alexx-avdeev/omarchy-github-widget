# GitHub contributions for the Omarchy bar

Your GitHub contribution chart, your open pull requests, and the pull requests
waiting for your review, one click away in the [Omarchy](https://omarchy.org) bar,
in your theme's colors. No setup: if you're signed in to GitHub with `gh`, it just works.

![The GitHub icon in the Omarchy bar, with the contribution chart open below it](docs/screenshot.png)

## Install

```bash
omarchy plugin add https://github.com/alexx-avdeev/omarchy-github-widget.git --enable
```

You'll be asked which section of the bar to put it in. To place it next to the
coding agents icon, as in the screenshot:

```bash
omarchy bar move alexx-avdeev.github --after omarchy.agents
```

If the icon doesn't appear, run `omarchy-restart-shell`.

## How to use it

| Action | What it does |
|---|---|
| Left click the GitHub icon | Opens the chart and pull requests. Click anywhere else to close it |
| Hover a square | Shows that day's date and number of contributions |
| Click a pull request | Opens it on GitHub |
| Middle click | Refreshes now |
| Right click | Opens your GitHub profile in the browser |

The chart covers the last year, one column per week, with Sunday at the top, as
on your GitHub profile. Grey squares are days without contributions; the
others are shaded in your theme's accent color, brighter for busier days. Below it are today's contributions,
the last 7 days, and your current and longest streaks. Switching themes
recolors it right away.

Under the chart are two lists, side by side:

- **Waiting for your review**: open pull requests where your review is
  requested, with their authors. Hover the bar icon to see how many.
- **Your pull requests**: the open pull requests you wrote.

Each holds up to 50, most recently updated first, and scrolls once it's longer
than about six rows.
Every row has the title, `owner/repo #number` and how long ago it was updated,
and a mark for its checks: a tick when they pass, a cross when they fail (in
your theme's urgent color), a clock while they run, and a plain pull request
icon when there are none. Tags mark drafts, approved pull requests, and ones
with changes requested.

It refreshes every 10 minutes. To change that (60 to 3600 seconds):

```bash
omarchy bar set alexx-avdeev.github refreshIntervalSec 300
```

## Signing in

There's nothing to configure. The widget uses the first of these it finds:

1. `$GH_TOKEN` or `$GITHUB_TOKEN`
2. The [GitHub CLI](https://cli.github.com) login (`gh auth login`)
3. A GitHub password or token saved in git's credential helper

If none is found, the chart says so and suggests `gh auth login`. The token is
only sent to `api.github.com`, and the widget only reads: your contribution
calendar and your open pull requests and review requests. It never prompts and never stores anything.

## Update and remove

```bash
omarchy plugin update alexx-avdeev.github
omarchy plugin remove alexx-avdeev.github
```

## Development

- `BarWidget.qml`, `manifest.json`, `i18n/`: the widget, written in QML for the
  Omarchy shell (Quickshell). Translations: English and Russian.
- `fetcher/`: the Rust source for `github-contrib`, which prints the calendar as JSON.
- `./build.sh`: rebuilds `github-contrib` at the repo root. Commit the result,
  because `omarchy plugin add` only clones the repo and builds nothing. The
  committed binary is for x86_64 Linux and needs only libc.

For live editing, link the repo in as the installed plugin:

```bash
ln -s "$PWD" ~/.config/omarchy/plugins/alexx-avdeev.github
```

If a change doesn't show up on the bar, run `omarchy-restart-shell`.

## License

MIT, see [LICENSE](LICENSE).
