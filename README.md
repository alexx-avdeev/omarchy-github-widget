# GitHub contributions for the Omarchy bar

A bar widget for the [Omarchy](https://omarchy.org) shell: the GitHub mark in the bar,
and on click your last year of contributions as a heatmap in the current theme's
accent color, with today, the last 7 days, and current and longest streaks.

No setup: the fetcher uses `$GH_TOKEN` / `$GITHUB_TOKEN`, then `gh auth token`,
then git's stored credential for github.com. It talks only to `api.github.com`
and refreshes every 10 minutes (the widget's `refreshIntervalSec` setting).

- Left click: open the chart · middle click: refresh · right click: open your profile

## Layout

- `plugin/` — the QML bar widget, manifest and translations (en, ru)
- `src/main.rs` — `github-contrib`, the Rust fetcher that prints the calendar as JSON

## Install

```bash
./install.sh
omarchy bar put alexey.github --after omarchy.agents
omarchy-restart-shell   # if the bar doesn't pick up the change
```

## License

MIT, see [LICENSE](LICENSE).
