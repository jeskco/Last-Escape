#!/usr/bin/env bash
# Downloads every team logo (dark + default variants, 500px) into the app bundle so logos are offline and instant.
# Files are named logo_<sport>_<teamId>.png and logo_<sport>_<teamId>_dark.png. Failures are tolerated per file.
set -u
OUT="NeonScore/Resources/Logos"
mkdir -p "$OUT"
for entry in "nba:basketball/nba" "nfl:football/nfl" "mlb:baseball/mlb" "nhl:hockey/nhl"; do
  sport="${entry%%:*}"; path="${entry##*:}"
  json="$(curl -sfL --max-time 30 "https://site.api.espn.com/apis/site/v2/sports/${path}/teams?limit=100" || true)"
  [ -z "$json" ] && { echo "no team list for $sport"; continue; }
  echo "$json" | jq -r '.sports[0].leagues[0].teams[].team | "\(.id) \(.logos[0].href // "")"' | while read -r id href; do
    [ -z "$href" ] && continue
    href="${href/http:/https:}"
    curl -sfL --max-time 30 -o "$OUT/logo_${sport}_${id}.png" "$href" || rm -f "$OUT/logo_${sport}_${id}.png"
    dark="${href/\/500\//\/500-dark\/}"
    curl -sfL --max-time 30 -o "$OUT/logo_${sport}_${id}_dark.png" "$dark" || rm -f "$OUT/logo_${sport}_${id}_dark.png"
  done
done
echo "logos: $(ls "$OUT" | wc -l) files, $(du -sh "$OUT" | cut -f1)"
