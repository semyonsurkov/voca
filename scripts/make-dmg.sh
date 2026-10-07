#!/usr/bin/env bash
# Сборка образа установки Voca-<версия>.dmg и архива Voca-<версия>.zip в каталог dist/.
#
#   ./scripts/make-dmg.sh
#
# Собирает конфигурацию Release, проверяет, что приложение подписано
# постоянным сертификатом, и упаковывает его в образ со ссылкой на
# «Программы». Ничего не публикует: выпуск в GitHub делает scripts/release.sh.
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP_DIR="$REPO_ROOT/apps/macos"
PRODUCT="$APP_DIR/build/Build/Products/Release/Voca.app"
DIST="$REPO_ROOT/dist"
VOLUME_ICON="$REPO_ROOT/design/brand/Voca.icns"

fail() { printf '\033[31mОшибка:\033[0m %s\n' "$1" >&2; exit 1; }
info() { printf '\033[36m==>\033[0m %s\n' "$1"; }

VERSION="$(sed -n 's/^[[:space:]]*MARKETING_VERSION:[[:space:]]*"\{0,1\}\([0-9][0-9.]*\)"\{0,1\}.*/\1/p' "$APP_DIR/project.yml" | head -1)"
[ -n "$VERSION" ] || fail "не нашёл MARKETING_VERSION в apps/macos/project.yml"

# Образ с ad-hoc подписью людям не отдаётся: у каждой сборки подпись своя,
# и обновление сбрасывало бы выданные разрешения.
# shellcheck source=lib/signing.sh
. "$REPO_ROOT/scripts/lib/signing.sh"
ensure_signing_config
IDENTITY="$(sed -n 's|^[[:space:]]*VOCA_SIGN_IDENTITY[[:space:]]*=[[:space:]]*||p' "$APP_DIR/Signing.xcconfig" \
  | tail -1 | sed -e 's|//.*$||' -e 's|[[:space:]]*$||')"
if [ -z "$IDENTITY" ] || [ "$IDENTITY" = "-" ]; then
  fail "образ не собирается с ad-hoc подписью. Создайте постоянный сертификат: ./scripts/signing-cert.sh"
fi

info "собираю Voca $VERSION"
"$REPO_ROOT/scripts/build-macos.sh" Release

SIGNED_BY="$(codesign -dvv "$PRODUCT" 2>&1 | sed -n 's/^Authority=//p' | head -1)"
[ "$SIGNED_BY" = "$IDENTITY" ] || fail "приложение подписано '$SIGNED_BY', ожидалось '$IDENTITY'"
codesign --verify --deep --strict "$PRODUCT" || fail "подпись приложения не проходит проверку"
BUILT_VERSION="$(defaults read "$PRODUCT/Contents/Info.plist" CFBundleShortVersionString)"
[ "$BUILT_VERSION" = "$VERSION" ] || fail "в собранном приложении версия $BUILT_VERSION, в project.yml $VERSION"

WORK="$(mktemp -d)"
MOUNT=""
cleanup() {
  [ -n "$MOUNT" ] && hdiutil detach "$MOUNT" -quiet 2>/dev/null || true
  rm -rf "$WORK"
}
trap cleanup EXIT

STAGE="$WORK/stage"
mkdir -p "$STAGE"
ditto "$PRODUCT" "$STAGE/Voca.app"
ln -s /Applications "$STAGE/Applications"

# Иконку тома можно включить только на смонтированном образе, поэтому образ
# сначала собирается доступным для записи, а сжимается последним шагом.
info "собираю образ"
RW="$WORK/rw.dmg"
hdiutil create -quiet -volname "Voca $VERSION" -srcfolder "$STAGE" -fs HFS+ -format UDRW -ov "$RW"
MOUNT="$(hdiutil attach "$RW" -nobrowse -noautoopen | sed -n 's|^/dev/[^[:space:]]*[[:space:]]*Apple_HFS[[:space:]]*||p' | head -1)"
[ -d "$MOUNT" ] || fail "не удалось смонтировать промежуточный образ"
cp "$VOLUME_ICON" "$MOUNT/.VolumeIcon.icns"
SetFile -a C "$MOUNT"
hdiutil detach "$MOUNT" -quiet
MOUNT=""

mkdir -p "$DIST"
OUT="$DIST/Voca-$VERSION.dmg"
hdiutil convert -quiet "$RW" -format UDZO -imagekey zlib-level=9 -ov -o "$OUT"

info "готово: $OUT ($(du -h "$OUT" | cut -f1 | tr -d ' '))"
info "SHA-256: $(shasum -a 256 "$OUT" | cut -d' ' -f1)"

# Архив для тех, кому удобнее распаковать приложение в «Загрузки» и запустить
# оттуда: при запуске Voca сама предложит перенести себя в программы.
# --keepParent кладёт в архив сам бандл, а не его содержимое, --sequesterRsrc
# переносит расширенные атрибуты в __MACOSX так же, как делает Finder.
ZIP="$DIST/Voca-$VERSION.zip"
rm -f "$ZIP"
ditto -c -k --sequesterRsrc --keepParent "$PRODUCT" "$ZIP"
info "готово: $ZIP ($(du -h "$ZIP" | cut -f1 | tr -d ' '))"
info "SHA-256: $(shasum -a 256 "$ZIP" | cut -d' ' -f1)"
