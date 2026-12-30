#!/usr/bin/env bash
# Takes the pictures for the README in English and Turkish and puts them into docs/. Needs ImageMagick and ffmpeg.
# GridDesk runs with a folder of sample files and photographs its own windows; see Screenshots.swift.
# The sample desktop shows up only after nobody has used the Mac for a minute, and goes away with the first touch.
# Only macOS's own apps and built-in sound devices are listed in the panel.
#
# Usage: scripts/screenshots.sh <work folder>
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
mkdir -p "${1:?usage: scripts/screenshots.sh <work folder>}"
WORK="$(cd "$1" && pwd)"
cd "$ROOT"
swift build
BIN="$(swift build --show-bin-path)/GridDesk"

# An app of its own, so that the settings of an installed GridDesk are neither used nor changed.
APP="$WORK/GridDesk Demo.app"
rm -rf "$APP" && mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/GridDesk"
cp -R Resources/*.lproj "$APP/Contents/Resources/"
sed -e "s/__VERSION__/$(cat VERSION)/g" -e "s/__BUILD__/1/g" -e "s/io.github.muratbulusx.GridDesk/io.github.muratbulusx.GridDesk.demo/" scripts/Info.plist > "$APP/Contents/Info.plist"
codesign --force --sign - "$APP" 2> /dev/null

tag() { # <file> <name> <colour number>
    xattr -wx com.apple.FinderInfo "$(printf '%018d%02x%044d' 0 $(($3 * 2)) 0)" "$1"
    xattr -wx com.apple.metadata:_kMDItemUserTags "$(python3 -c 'import plistlib,sys; print(plistlib.dumps([sys.argv[1]+"\n"+sys.argv[2]], fmt=plistlib.FMT_BINARY).hex())' "$2" "$3")" "$1"
}
fill() { mkdir -p "$1"; for i in $(seq 1 "$2"); do : > "$1/$i.txt"; done; }

samples() { # <en|tr>
    local d="$WORK/$1/files"; rm -rf "$WORK/$1"; mkdir -p "$d" "$WORK/$1/out"
    local folders tags report budget trip photo sunset talk clip archive right
    if [[ $1 == tr ]]; then
        folders=(Projeler Fotoğraflar Faturalar Okul Müzik); tags=(Mavi Yeşil Turuncu Mor)
        report="Dönem raporu" budget="Bütçe 2026" trip="Gezi planı" photo="Göl" sunset="Gün batımı" talk="Röportaj" clip="Klip" archive="Arşiv" right="Logo"
        printf '# Dönem raporu\n\nBu dönemde üç proje tamamlandı ve iki yeni proje başladı.\n\n## Öne çıkanlar\n\n- Yeni web sitesi yayında\n- Destek yanıt süresi iki güne indi\n- Bütçe hedefin altında kaldı\n\n## Sıradaki adımlar\n\nEkip önümüzdeki dönem mobil uygulamaya odaklanacak.\n' > "$d/$report.md"
        printf '# Gezi planı\n\n## 1. gün\n\nSabah varış, öğleden sonra şehir turu.\n\n## 2. gün\n\nGöl kenarında yürüyüş ve piknik.\n\n## 3. gün\n\nMüze, ardından dönüş.\n' > "$d/$trip.md"
        printf 'Kalem;Ocak;Şubat;Mart\nKira;1200;1200;1200\nYemek;480;455;510\nUlaşım;90;85;110\nDiğer;150;210;130\n' > "$d/$budget.csv"
    else
        folders=(Projects Photos Invoices School Music); tags=(Blue Green Orange Purple)
        report="Quarterly report" budget="Budget 2026" trip="Trip plan" photo="Lake" sunset="Sunset" talk="Interview" clip="Clip" archive="Archive" right="Logo"
        printf '# Quarterly report\n\nThree projects were finished this quarter and two new ones started.\n\n## Highlights\n\n- The new website is online\n- Support answers within two days\n- Spending stayed below budget\n\n## Next steps\n\nThe team will focus on the mobile app.\n' > "$d/$report.md"
        printf '# Trip plan\n\n## Day 1\n\nArrival in the morning, city walk in the afternoon.\n\n## Day 2\n\nHike and picnic at the lake.\n\n## Day 3\n\nMuseum, then the way back.\n' > "$d/$trip.md"
        printf 'Item,January,February,March\nRent,1200,1200,1200\nFood,480,455,510\nTransport,90,85,110\nOther,150,210,130\n' > "$d/$budget.csv"
    fi
    fill "$d/${folders[0]}" 6; fill "$d/${folders[1]}" 24; fill "$d/${folders[2]}" 3; fill "$d/${folders[3]}" 9; fill "$d/${folders[4]}" 12
    tag "$d/${folders[0]}" "${tags[0]}" 4; tag "$d/${folders[1]}" "${tags[1]}" 2; tag "$d/${folders[2]}" "${tags[2]}" 7; tag "$d/${folders[3]}" "${tags[3]}" 3
    "$BIN" --convert docx "$d/$report.md"; "$BIN" --convert pdf "$d/$trip.md"; "$BIN" --convert xlsx "$d/$budget.csv"
    rm "$d/$report.md" "$d/$trip.md" "$d/$budget.csv"
    magick -size 1600x1067 gradient:'#2b6cb0-#bfe3ff' -fill '#3f6f5a' -draw 'polygon 0,700 420,380 800,690 1180,330 1600,680 1600,1067 0,1067' -fill '#5fa8d3' -draw 'rectangle 0,760 1600,1067' "$d/$photo.jpg"
    magick -size 1600x1067 gradient:'#ff7e5f-#feb47b' -fill '#fff1c9' -draw 'circle 800,640 800,500' -fill '#4a2c4d' -draw 'polygon 0,820 500,700 1000,830 1600,720 1600,1067 0,1067' "$d/$sunset.png"
    magick docs/icon.png "$d/$right.png"
    ffmpeg -loglevel error -y -f lavfi -i "sine=frequency=300:duration=95" "$d/$talk.m4a"
    ffmpeg -loglevel error -y -loop 1 -i "$d/$sunset.png" -t 12 -vf scale=1280:-2 -pix_fmt yuv420p "$d/$clip.mp4"
    (cd "$d" && zip -q "$archive.zip" "$photo.jpg" "$sunset.png")
    # Icons start at the top left; the logo shows that they stay wherever they are put.
    python3 - "$d/.griddesk-layout.json" "${folders[@]}" "$report.docx" "$budget.xlsx" "$trip.pdf" "$photo.jpg" "$sunset.png" "$clip.mp4" "$talk.m4a" "$archive.zip" "$right.png" <<'PY'
import json, sys
names = sys.argv[2:]
cells = {n: {"col": i // 5, "row": i % 5} for i, n in enumerate(names)}
cells[names[-1]] = {"col": 6, "row": 2}
json.dump({"version": 1, "displays": {"main": cells}}, open(sys.argv[1], "w"), ensure_ascii=False)
PY
    echo "$clip.mp4" > "$WORK/$1/convert"
}

shoot() { # <en|tr>
    GRIDDESK_DEMO_DIR="$WORK/$1/files" "$APP/Contents/MacOS/GridDesk" --screenshots "$WORK/$1/out" "$(cat "$WORK/$1/convert")" "$WORK/silence.m4a" -AppleLanguages "($1)" -AppleLocale "$([[ $1 == tr ]] && echo tr_TR || echo en_US)" 2>&1 | grep --line-buffered -v attributedString
}

crop() { # <en|tr>
    local out="$WORK/$1/out" to="docs/$1" name x y w h height
    mkdir -p "$to"
    height=$(($(magick identify -format %h "$out/system.png" 2> /dev/null) / 2))
    save() { magick "$out/$1.png" -crop "$2" +repage -resize "$3" -strip -quality 88 "$to/$4.webp" 2> /dev/null; } # sizes in pixels, two per point
    save system "x1380+0+60" 2000x hero
    save menu "1320x980+0+60" 1320x convert
    # "system at (967.0, 303.0, 382.0, 651.0)": the frame of the panel in points, from the bottom left.
    sed -nE 's/^([a-z]+) at \(([0-9]+)[^,]*, ([0-9]+)[^,]*, ([0-9]+)[^,]*, ([0-9]+).*/\1 \2 \3 \4 \5/p' "$WORK/$1/log" | while read -r name x y w h; do
        save "$name" "$((w * 2))x$((h * 2))+$((x * 2))+$(((height - y - h) * 2))" 764x "panel-$name"
    done
}

rm -f "$WORK/lock"
ffmpeg -loglevel error -y -f lavfi -i anullsrc=r=44100:cl=stereo -t 600 "$WORK/silence.m4a"
for language in en tr; do samples "$language"; done
trap 'kill $(jobs -p) 2> /dev/null; pkill -f "QuickTime Player -MGPlayMovieOnOpen"' EXIT
shoot en > "$WORK/en/log" & shoot tr > "$WORK/tr/log" & wait
cat "$WORK"/{en,tr}/log
for language in en tr; do crop "$language"; done
defaults delete io.github.muratbulusx.GridDesk.demo 2> /dev/null || true
rm -f "$HOME/Library/Preferences/io.github.muratbulusx.GridDesk.demo.plist"
