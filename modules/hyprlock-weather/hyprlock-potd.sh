# Bake the lock background: Bing picture of the day (refetched at most every 6h) with the Today/Tomorrow
# cards drawn in, plus the card label text hyprlock draws on top of them.
dir="${XDG_CACHE_HOME:-$HOME/.cache}/hyprlock"
mkdir -p "$dir"
if [[ ! -f $dir/potd.jpg || $(($(date +%s) - $(stat -c %Y "$dir/potd.jpg"))) -gt 21600 ]]; then
  meta=$(curl -fsS 'https://www.bing.com/HPImageArchive.aspx?format=js&idx=0&n=1&mkt=en-US')
  curl -fsS -o "$dir/potd.jpg.tmp" "https://www.bing.com$(jq -r '.images[0].urlbase' <<<"$meta")_UHD.jpg"
  mv "$dir/potd.jpg.tmp" "$dir/potd.jpg"
  jq -r '.images[0] | "\(.title)\n\(.copyright)"' <<<"$meta" >"$dir/potd.txt"
fi

# Each card's height follows its column (weather + agenda), measured with the same pango hyprlock uses.
# markup goes through a file: inline pango: text mangles entities like &amp;
pango_h() {
  local f
  f=$(mktemp)
  printf "<span font='CaskaydiaCove Nerd Font Mono 38'>%s</span>" "$1" >"$f"
  magick -density 96 -background none pango:@"$f" -format %h info:
  rm -f "$f"
}
# Each label is rendered once here and written out for hyprlock to cat (see the end), so the text
# always matches the cards baked under it. Events drop off the end, behind a "+N more" line, until
# the card ends 50px above the screen's bottom edge (card bottom = text height + 110, of 1440).
card() {
  local out max
  out=$(${weather} "$1")
  max=$(grep -c "foreground='#f0cfa0'" <<<"$out" || true)
  while ((max > 0 && $(pango_h "$out") > 1280)); do
    max=$((max - 1))
    out=$(${weather} "$1" --max "$max")
  done
  printf '%s\n' "$out"
}
text0=$(card 0) text1=$(card 1)
texts=("$text0" "$text1")
b0=$((($(pango_h "$text0") + 110) * 3 / 2))
b1=$((($(pango_h "$text1") + 110) * 3 / 2))
# Agenda event bars + a faint band behind every other event. Events are runs of lines carrying the
# (invisible) ▍ marker; each run is located by measuring the label prefix that ends at it with pango.
stripes=() bars=()
for d in 0 1; do
  mapfile -t lines <<<"${texts[d]}"
  block=0 start=-1 x=$((80 + d * 810))
  for ((k = 0; k <= ${#lines[@]}; k++)); do
    if [[ $k -lt ${#lines[@]} && ${lines[k]} == *▍* ]]; then
      ((start < 0)) && start=$k
    elif ((start >= 0)); then
      top=$((80 + $(pango_h "$(printf '%s\n' "${lines[@]:0:start}")")))
      bot=$((80 + $(pango_h "$(printf '%s\n' "${lines[@]:0:k}")")))
      color=$(grep -o "foreground='#[0-9a-f]*' alpha='1'" <<<"${lines[start]}" | cut -d"'" -f2)
      bars+=(-fill "$color" -draw "rectangle $((x * 3 / 2)),$((top * 3 / 2)) $(((x + 5) * 3 / 2)),$((bot * 3 / 2))")
      ((block % 2 == 1)) && stripes+=(-draw "roundrectangle $(((x - 16) * 3 / 2)),$(((top - 4) * 3 / 2)) $(((x + 716) * 3 / 2)),$(((bot + 4) * 3 / 2)) 15,15")
      block=$((block + 1)) start=-1
    fi
  done
done

# the graph sits in the 6 blank rows under the icon + description row
gtop=$((80 + $(pango_h "$(sed -n 1,2p <<<"$text0")") + 10))

# Rain area (0-100%, gridlines at 50/100) + temperature line per day; temperature shares one scale
# across both days (the high/low numbers sit in the weather row above).
graphs=()
if [[ -f $dir/wttr.json ]]; then
  mapfile -t graphs < <(jq -r --argjson top "$gtop" --argjson now "$(($(date +%-H) * 60 + $(date +%-M)))" '
    def S: . * 1.5 | floor;
    [.weather[0,1].hourly | map({h: ((.time | tonumber) / 100), t: (.tempF | tonumber), r: (.chanceofrain | tonumber)})]
    # 3-hourly samples stop at 9pm: run each day to the next midnight (today via the first sample of tomorrow)
    | [(.[0] + [.[1][0] | .h = 24]), (.[1] + [.[1][-1] | .h = 24])] as $d
    | ([$d[][] .t] | min - 2) as $lo | ([$d[][] .t] | max + 2) as $hi
    | ($top + 32) as $y0 | 120 as $H
    | range(0; 2) as $i
    | (80 + $i * 810) as $x0
    | def X(h): ($x0 + h / 24 * 700) | S;
      def Y(f): ($y0 + $H - f * $H) | S;
      def T(t): Y((t - $lo) / ($hi - $lo));
      ($d[$i] | map("\(X(.h)),\(Y(.r / 100))") | join(" ")) as $rain
    | ($d[$i] | map("\(X(.h)),\(T(.t))") | join(" ")) as $temp
    | "-stroke", "rgba(242,238,251,0.18)", "-strokewidth", "2", "-fill", "none",
      "-draw", "line \(X(0)),\(Y(1)) \(X(24)),\(Y(1))", "-draw", "line \(X(0)),\(Y(0.5)) \(X(24)),\(Y(0.5))",
      "-fill", "rgba(122,162,247,0.30)", "-stroke", "#7aa2f7", "-strokewidth", "3",
      "-draw", "polygon \(X(0)),\(Y(0)) \($rain) \(X(24)),\(Y(0))",
      "-fill", "none", "-stroke", "#e0af68", "-strokewidth", "4.5", "-draw", "polyline \($temp)",
      (if $i == 0 then "-stroke", "#bb9af7", "-strokewidth", "7", "-draw", "stroke-dasharray 14 10 line \(X($now / 60)),\(Y(1) - 6) \(X($now / 60)),\(Y(0))" else empty end),
      "-stroke", "none", "-fill", "rgba(242,238,251,0.75)", "-pointsize", "30",
      (["6:6a", "12:12p", "18:6p", "24:12a"][] | split(":") | "-annotate", "+\(X(.[0] | tonumber) - (if .[0] == "24" then 44 else 18 end))+\(Y(0) + 36)", .[1])
  ' "$dir/wttr.json")
fi

# ponytail: rects hardcoded for 2560x1440 (input-field 512x72 at bottom-right -50,110; info columns 700+110+700 at 80,80 in 760px cards with 50px gap/margins), scaled x1.5 to the 3840x2160 image
cards=(-draw "roundrectangle 75,75 1215,$b0 36,36" -draw "roundrectangle 1290,75 2430,$b1 36,36")
magick -respect-parentheses "$dir/potd.jpg" -resize '3840x2160^' -gravity center -extent 3840x2160 +gravity \
  \( +clone -blur 0x25 -fill 'rgba(0,0,0,0.25)' -draw 'rectangle 0,0 3840,2160' \
  \( -size 3840x2160 xc:black -fill white -draw 'roundrectangle 2997,1887 3765,1995 22,22' "${cards[@]}" \) \
  -alpha off -compose CopyOpacity -composite \) -compose over -composite \
  -fill 'rgba(26,23,38,0.55)' "${cards[@]}" \
  -fill 'rgba(242,238,251,0.11)' "${stripes[@]}" \
  "${bars[@]}" \
  \( -size 3840x2160 -define gradient:angle=45 gradient:'rgba(187,154,247,0.93)-rgba(157,124,216,0.93)' \
  \( -size 3840x2160 xc:black -fill none -stroke white -strokewidth 4.5 "${cards[@]}" \) \
  -alpha off -compose CopyOpacity -composite \) -compose over -composite \
  -font "$(fc-match -f '%{file}' Inter)" -pointsize 30 "${graphs[@]}" \
  "$dir/potd-lock.tmp.jpg"
for d in 0 1; do
  printf '%s\n' "${texts[d]}" >"$dir/card-$d.tmp"
  ${weather} "$d" --hilo >"$dir/hilo-$d.tmp"
done
# atomic swaps: hyprlock rereads these on its timers
for d in 0 1; do
  mv "$dir/card-$d.tmp" "$dir/card-$d.txt"
  mv "$dir/hilo-$d.tmp" "$dir/hilo-$d.txt"
done
mv "$dir/potd-lock.tmp.jpg" "$dir/potd-lock.jpg"

# SIGUSR2 makes a running hyprlock reload the background and the card labels now, together, instead
# of each on its own timer. Only hyprlock older than 30s: it installs the handler after taking the
# session lock, and before that the signal's default action would kill it.
mapfile -t pids < <(pgrep -x -O 30 hyprlock || true)
if ((${#pids[@]})); then
  kill -USR2 "${pids[@]}"
fi
