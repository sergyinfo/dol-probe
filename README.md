# dol-watch

Daily check of the DOL OFLC performance page for new H-1B LCA disclosure releases,
feeding the [h1b.report](https://h1b.report) pipeline. It replaced a residential
launchd agent after DOL started denying Ukrainian IP addresses (2026-10-31); a
GitHub-hosted runner in the US reads the page with plain curl.

On a new release it downloads **every file of that fiscal year** (DOL now publishes
disjoint quarter files), checks each is an LCA disclosure workbook, and, depending
on the `DOL_MODE` repository variable:

| `DOL_MODE` | Does |
|---|---|
| `detect` (default) | notifies Discord; nothing uploaded, state unchanged |
| `upload` | uploads the files to the S3 inbox and advances state |
| `burst` | also fires the pipeline (`lca.manual` / `build.run`) |

State: branch `state`, file `last-release` (`YYYY-Q`).
Secrets: `AWS_ACCESS_KEY_ID`, `AWS_SECRET_ACCESS_KEY` (upload-only key),
`DOL_S3_BUCKET`, `DISCORD_BOT_TOKEN`. Variables: `DOL_MODE`, `DISCORD_CHANNEL_ID`.

Run by hand: Actions → dol-watch → Run workflow (`force` re-downloads the newest release).
