#!/usr/bin/env bash
# watch.sh — find the newest DOL LCA disclosure release and, when it is newer than
# the last one processed, download EVERY file of that fiscal year into OUT_DIR.
#
# Why every file: since the FY2026 Q4 release (2026-11-16) DOL publishes a fiscal
# year as DISJOINT quarter files (Q1..Q4 each hold only their own cases), not as
# cumulative ones. The LCA harvester rebuilds a year from its complete file set
# and refuses a set with a missing quarter (apps/harvester/plan.js in the LCA repo).
#
# Plain curl, identifying as itself. DOL denies Ukrainian IPs (2026-10-31 on), so
# this runs on a GitHub-hosted runner in the US; one page read a day, one download
# per release (none in detect mode).
#
# Env: STATE (last processed "YYYY-Q"), NOTIFIED (last release already announced),
# OUT_DIR, DOWNLOAD ("1" = download the files; detect mode leaves it off), FORCE ("1" =
# treat the newest as new), START_YEAR (default 2020).
# Writes key=value lines to $GITHUB_OUTPUT (or stdout): newest, state, new, announce,
# year, files.
set -euo pipefail
export LC_ALL=C
DOL_URL="https://www.dol.gov/agencies/eta/foreign-labor/performance"
STATE="${STATE:-0000-0}"
OUT_DIR="${OUT_DIR:-./files}"
START_YEAR="${START_YEAR:-2020}"
OUT="${GITHUB_OUTPUT:-/dev/stdout}"
here="$(cd "$(dirname "$0")" && pwd)"

page="$(mktemp)"
code="$(curl -sS --retry 3 --retry-all-errors -o "$page" -w '%{http_code}' "$DOL_URL")"
if [ "$code" != 200 ] || grep -q '<title>Access Denied' "$page"; then
  ref="$(grep -oE 'Reference[^<]*' "$page" | head -1 || true)"
  echo "::error::DOL page not readable (HTTP $code) ${ref}"
  exit 2
fi

# hrefs of LCA disclosure files; DOL has misspelt the name ("Dislclosure"), so the
# match tolerates it but still excludes the LCA_Appendix_A / LCA_Worksites sub-files.
# One link per canonical file name (the page may link a file twice, or under the
# misspelt name too).
links="$(grep -oE 'href="[^"]*\.xlsx"' "$page" | sed -E 's/^href="//; s/"$//' \
  | grep -E '/LCA_Dis[A-Za-z]*closure_Data_FY20[0-9]{2}(_Q[1-4])?\.xlsx$' \
  | awk '{ n = $0; sub(/.*\//, "", n); sub(/^LCA_Dis[A-Za-z]*closure_Data/, "LCA_Disclosure_Data", n); if (!(n in seen)) { seen[n] = 1; print } }' || true)"
[ -n "$links" ] || { echo "::error::no LCA disclosure links on the DOL page (layout change?)"; exit 3; }

best=""; while IFS= read -r href; do
  name="${href##*/}"
  [[ "$name" =~ FY(20[0-9][0-9]) ]]; year="${BASH_REMATCH[1]}"
  [ "$year" -lt "$START_YEAR" ] && continue
  if [[ "$name" =~ _Q([1-4]) ]]; then q="${BASH_REMATCH[1]}"; else q=4; fi
  [[ -z "$best" || "$year-$q" > "$best" ]] && best="$year-$q"
done <<< "$links"
[ -n "$best" ] || { echo "::error::no in-scope LCA disclosure file"; exit 3; }
echo "newest on page: $best; last processed: $STATE"
{ echo "newest=$best"; echo "state=$STATE"; } >> "$OUT"

if [[ ! "$best" > "$STATE" ]] && [ "${FORCE:-}" != 1 ]; then
  echo "no new release"; echo "new=false" >> "$OUT"; exit 0
fi
# Announce a release once (detect mode never advances STATE).
if [[ "$best" > "${NOTIFIED:-0000-0}" ]] || [ "${FORCE:-}" = 1 ]; then echo "announce=true" >> "$OUT"; else echo "announce=false" >> "$OUT"; fi

year="${best%-*}"; maxq="${best#*-}"
abs() { case "$1" in http*) echo "$1" ;; *) echo "https://www.dol.gov$1" ;; esac; }
year_links="$(printf '%s\n' "$links" | grep -E "FY${year}(_Q[1-4])?\.xlsx$")"
annual="$(printf '%s\n' "$year_links" | grep -E "FY${year}\.xlsx$" | tail -1 || true)"
if [ -n "$annual" ]; then
  set_links="$annual"
else
  set_links=""
  for q in $(seq 1 "$maxq"); do
    l="$(printf '%s\n' "$year_links" | grep -E "_Q${q}\.xlsx$" || true)"
    n="$(printf '%s' "$l" | grep -c . || true)"
    [ "$n" = 1 ] || { echo "::error::FY$year Q$q: expected one file on the page, found $n"; exit 4; }
    set_links="$set_links$l"$'\n'
  done
fi

files=""
if [ "${DOWNLOAD:-}" != 1 ]; then
  # Detect mode: the set is complete on the page; list it, download nothing.
  while IFS= read -r href; do
    [ -n "$href" ] || continue
    files="$files$(printf '%s' "${href##*/}" | sed -E 's/^LCA_Dis[A-Za-z]*closure_Data/LCA_Disclosure_Data/') "
  done <<< "$set_links"
  { echo "new=true"; echo "year=$year"; echo "files=${files% }"; } >> "$OUT"
  exit 0
fi
mkdir -p "$OUT_DIR"
while IFS= read -r href; do
  [ -n "$href" ] || continue
  # Save under the canonical name: DOL has misspelt it ("Dislclosure"), and the LCA
  # harvester only matches LCA_Disclosure_Data_FY…, so a misspelt file would be ignored.
  url="$(abs "$href")"; name="$(printf '%s' "${href##*/}" | sed -E 's/^LCA_Dis[A-Za-z]*closure_Data/LCA_Disclosure_Data/')"
  echo "downloading $url"
  curl -fsS --retry 3 --retry-all-errors -o "$OUT_DIR/$name" "$url"
  python3 "$here/check_xlsx.py" "$OUT_DIR/$name"
  files="$files$name "
  sleep 3
done <<< "$set_links"

{ echo "new=true"; echo "year=$year"; echo "files=${files% }"; } >> "$OUT"
