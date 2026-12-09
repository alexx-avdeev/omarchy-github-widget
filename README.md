# GitHub contributions for the Omarchy bar

A bar widget for the [Omarchy](https://omarchy.org) shell: the GitHub mark in the bar,
and on click your last year of contributions as a heatmap in the current theme's
accent color, with today, the last 7 days, and current and longest streaks.

No setup: the fetcher uses `$GH_TOKEN` / `$GITHUB_TOKEN`, then `gh auth token`,
then git's stored credential for github.com. It talks only to `api.github.com`
and refreshes every 10 minutes (the widget's `refreshIntervalSec` setting).

- Left click: open the chart · middle click: refresh · right click: open your profile

## Install

```bash
omarchy plugin add https://github.com/alexx-avdeev/omarchy-github-widget.git --enable
```

It installs as `alexx-avdeev.github`. To put it next to the coding agents icon:

```bash
omarchy bar move alexx-avdeev.github --after omarchy.agents
```

Update later with `omarchy plugin update alexx-avdeev.github`.

The fetcher is a prebuilt x86_64 Linux binary (`github-contrib`) that needs only
libc, so nothing is compiled on install.

## Development

- `BarWidget.qml`, `manifest.json`, `i18n/`: the widget (Quickshell QML)
- `fetcher/`: the Rust source for `github-contrib`, which prints the calendar as JSON
- `./build.sh`: rebuilds `github-contrib` at the repo root; commit the result

For live editing, link the repo in as the installed plugin:

```bash
ln -s "$PWD" ~/.config/omarchy/plugins/alexx-avdeev.github
```

If a change doesn't show up on the bar, run `omarchy-restart-shell`.

## License

MIT, see [LICENSE](LICENSE).
