#!/usr/bin/env bash
# Генерация растровых ассетов логотипа из design/brand/*.svg.
#
#   ./scripts/brand-assets.sh
#
# Нужен только тому, кто меняет знак: результат коммитится, и сборке
# приложения rsvg-convert не требуется. Установка: brew install librsvg
#
# Геометрия знака живёт только в mark.svg. app-icon.svg и logo.svg задают
# подложку и место знака, скрипт подставляет в них mark.svg белым.
# mark-menubar.svg отдельный, упрощённый рисунок знака для 18 точек.
#
# Что генерируется:
#   AppIcon.appiconset     иконка приложения 16–1024: mark.svg на app-icon.svg
#   VocaIcon.imageset      логотип внутри приложения: mark.svg на logo.svg, PDF
#   MenuBarIcon.imageset   шаблон строки меню из mark-menubar.svg, PDF 18 pt
#   design/brand/Voca.icns иконка тома для образа установки
#   docs/assets/logo.png   логотип для README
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

TMP_DIR="$(mktemp -d)"
trap 'rm -rf "$TMP_DIR"' EXIT

png() { rsvg-convert -w "$2" -h "$2" "$1" -o "$3" </dev/null; }

# Подставляет белый знак из mark.svg на место комментария MARK в подложке.
compose() {
  local template="$1" out="$2" mark="$TMP_DIR/mark-white.svg"
  grep -q '<!-- MARK' "$BRAND/$template" || fail "в $template нет метки MARK, иконка вышла бы без знака"
  sed -e '1d' -e '$d' -e 's/#000000/#FFFFFF/g' "$BRAND/mark.svg" > "$mark"
  # Цвет после экспорта из редактора бывает записан иначе, и знак вышел бы
  # чёрным на градиенте: перекрашивается только точное #000000.
  if grep -qiE '#000[^0-9a-f]|#000000|black' "$mark"; then
    fail "в mark.svg цвет записан не как #000000, перекрасить знак в белый нельзя"
  fi
  awk -v mark="$mark" '/<!-- MARK/ { while ((getline line < mark) > 0) print line; next } { print }' \
    "$BRAND/$template" > "$out"
}
compose app-icon.svg "$TMP_DIR/app-icon.svg"
compose logo.svg "$TMP_DIR/logo.svg"

info "иконка приложения"
APPICON="$ASSETS/AppIcon.appiconset"
for size in 16 32 64 128 256 512 1024; do
  png "$TMP_DIR/app-icon.svg" "$size" "$APPICON/icon_$size.png"
done

# PDF вместо пары PNG: интерфейс рисует логотип от 18 до 96 точек, и вектор
# остаётся чётким на любом из них без отдельного файла под каждый размер.
info "логотип внутри приложения"
VOCAICON="$ASSETS/VocaIcon.imageset"
rm -f "$VOCAICON"/*.png
rsvg-convert -f pdf "$TMP_DIR/logo.svg" -o "$VOCAICON/VocaIcon.pdf" </dev/null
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
# 72 dpi, чтобы 18 пикселей стали 18 пунктами страницы: при 96 dpi по
# умолчанию значок выходил на четверть меньше соседних системных.
rsvg-convert -f pdf --dpi-x 72 --dpi-y 72 -w 18 -h 18 "$BRAND/mark-menubar.svg" -o "$MENUBAR/MenuBarIcon.pdf" </dev/null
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

# README показывает логотип картинкой: GitHub не подставит знак в шаблон.
info "логотип для README"
png "$TMP_DIR/logo.svg" 256 "$REPO_ROOT/docs/assets/logo.png"

info "иконка тома для образа установки"
ICONSET="$TMP_DIR/Voca.iconset"
mkdir -p "$ICONSET"
for size in 16 32 128 256 512; do
  png "$TMP_DIR/app-icon.svg" "$size" "$ICONSET/icon_${size}x${size}.png"
  png "$TMP_DIR/app-icon.svg" "$((size * 2))" "$ICONSET/icon_${size}x${size}@2x.png"
done
iconutil -c icns "$ICONSET" -o "$BRAND/Voca.icns"

info "готово"
