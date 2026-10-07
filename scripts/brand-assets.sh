#!/usr/bin/env bash
# Генерация растровых ассетов логотипа из design/brand/*.svg.
#
#   ./scripts/brand-assets.sh
#
# Нужен только тому, кто меняет знак: результат коммитится, и сборке
# приложения rsvg-convert не требуется. Установка: brew install librsvg
#
# Что генерируется:
#   AppIcon.appiconset     иконка приложения 16–1024 из app-icon.svg
#   VocaIcon.imageset      логотип внутри приложения из logo.svg, вектор PDF
#   MenuBarIcon.imageset   шаблон для строки меню из mark-menubar.svg, вектор PDF
#   design/brand/Voca.icns иконка тома для образа установки
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BRAND="$REPO_ROOT/design/brand"
ASSETS="$REPO_ROOT/apps/macos/Sources/Voca/Assets.xcassets"

fail() { printf '\033[31mОшибка:\033[0m %s\n' "$1" >&2; exit 1; }
info() { printf '\033[36m==>\033[0m %s\n' "$1"; }

command -v rsvg-convert >/dev/null 2>&1 || fail "не найден rsvg-convert. Установите: brew install librsvg"
command -v iconutil >/dev/null 2>&1 || fail "не найден iconutil, он входит в Command Line Tools: xcode-select --install"

# Без фиксированной даты cairo пишет в PDF время генерации, и каждый
# повторный запуск менял бы файлы в git при неизменном SVG.
export SOURCE_DATE_EPOCH=0

png() { rsvg-convert -w "$2" -h "$2" "$1" -o "$3" </dev/null; }

info "иконка приложения"
APPICON="$ASSETS/AppIcon.appiconset"
for size in 16 32 64 128 256 512 1024; do
  png "$BRAND/app-icon.svg" "$size" "$APPICON/icon_$size.png"
done

# PDF вместо пары PNG: интерфейс рисует логотип от 18 до 96 точек, и вектор
# остаётся чётким на любом из них без отдельного файла под каждый размер.
info "логотип внутри приложения"
VOCAICON="$ASSETS/VocaIcon.imageset"
rm -f "$VOCAICON"/*.png
rsvg-convert -f pdf "$BRAND/logo.svg" -o "$VOCAICON/VocaIcon.pdf" </dev/null
cat > "$VOCAICON/Contents.json" <<'JSON'
{
  "images" : [
    { "filename" : "VocaIcon.pdf", "idiom" : "universal" }
  ],
  "info" : { "author" : "xcode", "version" : 1 },
  "properties" : { "preserves-vector-representation" : true }
}
JSON

# template-rendering-intent отдаёт окраску системе: значок становится чёрным
# или белым под строку меню без кода, а красный во время записи задаётся
# в приложении поверх шаблона.
info "значок строки меню"
MENUBAR="$ASSETS/MenuBarIcon.imageset"
mkdir -p "$MENUBAR"
rsvg-convert -f pdf -w 18 -h 18 "$BRAND/mark-menubar.svg" -o "$MENUBAR/MenuBarIcon.pdf" </dev/null
cat > "$MENUBAR/Contents.json" <<'JSON'
{
  "images" : [
    { "filename" : "MenuBarIcon.pdf", "idiom" : "universal" }
  ],
  "info" : { "author" : "xcode", "version" : 1 },
  "properties" : {
    "preserves-vector-representation" : true,
    "template-rendering-intent" : "template"
  }
}
JSON

info "иконка тома для образа установки"
ICONSET="$(mktemp -d)/Voca.iconset"
mkdir -p "$ICONSET"
for size in 16 32 128 256 512; do
  png "$BRAND/app-icon.svg" "$size" "$ICONSET/icon_${size}x${size}.png"
  png "$BRAND/app-icon.svg" "$((size * 2))" "$ICONSET/icon_${size}x${size}@2x.png"
done
iconutil -c icns "$ICONSET" -o "$BRAND/Voca.icns"
rm -rf "$(dirname "$ICONSET")"

info "готово"
