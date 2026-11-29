#!/usr/bin/env bash
# Установка движка voca-asr в ~/.local/bin для инструментов вне Voca.
#
#   ./scripts/install-engine.sh [путь к Voca.app или к voca-asr]
#
# Без аргумента берётся установленное приложение, затем сборка из репозитория.
# Скрипт повторяемый: совпадающие файлы не перезаписываются.
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP_DIR="$REPO_ROOT/apps/macos"
BIN_DIR="${HOME}/.local/bin"
LIB_DIR="${HOME}/.local/lib/voca-asr"
DESTINATION="$BIN_DIR/voca-asr"
DESTINATION_LIBRARY="$LIB_DIR/libonnxruntime.1.dylib"
VERSION_FILE="$LIB_DIR/version"

fail() { printf '\033[31mОшибка:\033[0m %s\n' "$1" >&2; exit 1; }
info() { printf '\033[36m==>\033[0m %s\n' "$1"; }
warn() { printf '\033[33mВнимание:\033[0m %s\n' "$1" >&2; }

# --- Источник ----------------------------------------------------------------

SOURCE="${1:-}"
if [ -z "$SOURCE" ]; then
  for candidate in \
    "/Applications/Voca.app" \
    "${HOME}/Applications/Voca.app" \
    "$APP_DIR/build/Build/Products/Release/Voca.app" \
    "$APP_DIR/build/Build/Products/Debug/Voca.app"; do
    if [ -x "$candidate/Contents/MacOS/voca-asr" ]; then
      SOURCE="$candidate"
      break
    fi
  done
fi
[ -n "$SOURCE" ] || fail "не нашёл собранный voca-asr. Соберите приложение ./scripts/build-macos.sh или передайте путь к Voca.app"

# Относительный путь превращается в абсолютный: подсказка с манифестами и
# файл версии не должны зависеть от каталога, из которого запустили скрипт.
if [ -d "$SOURCE" ]; then
  SOURCE="$(cd "$SOURCE" && pwd)"
else
  SOURCE="$(cd "$(dirname "$SOURCE")" && pwd)/$(basename "$SOURCE")"
fi

if [ -d "$SOURCE" ]; then
  SOURCE_APP="$SOURCE"
  SOURCE_BINARY="$SOURCE/Contents/MacOS/voca-asr"
  SOURCE_LIBRARY="$SOURCE/Contents/Frameworks/libonnxruntime.1.dylib"
else
  SOURCE_BINARY="$SOURCE"
  SOURCE_LIBRARY="$APP_DIR/vendor/onnxruntime/lib/libonnxruntime.1.dylib"
  # Бинарник могли передать путём внутри бандла: версия тогда берётся из
  # Info.plist приложения, чтобы установленная копия не отвечала `dev`.
  CANDIDATE="$(cd "$(dirname "$SOURCE_BINARY")/../.." 2>/dev/null && pwd || true)"
  if [ -n "$CANDIDATE" ] && [ -f "$CANDIDATE/Contents/Info.plist" ]; then
    SOURCE_APP="$CANDIDATE"
  else
    SOURCE_APP=""
  fi
fi
[ -x "$SOURCE_BINARY" ] || fail "движок не найден: $SOURCE_BINARY"
[ -f "$SOURCE_LIBRARY" ] || fail "библиотека onnxruntime не найдена: $SOURCE_LIBRARY (соберите приложение скриптом build-macos.sh)"

VERSION=""
if [ -n "$SOURCE_APP" ]; then
  VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$SOURCE_APP/Contents/Info.plist" 2>/dev/null || true)"
fi

# --- Установка ---------------------------------------------------------------

install_if_changed() {
  local source="$1" destination="$2" mode="$3"
  if [ ! -L "$destination" ] && [ -f "$destination" ] && cmp -s "$source" "$destination"; then
    info "уже установлено: $destination"
    return
  fi
  mkdir -p "$(dirname "$destination")"
  # install поверх симлинка заменил бы цель, а не ссылку: прежняя установка
  # в репозитории должна уступить место настоящей копии.
  rm -f "$destination"
  install -m "$mode" "$source" "$destination"
  info "установлено: $destination"
}

mkdir -p "$BIN_DIR" "$LIB_DIR"
install_if_changed "$SOURCE_BINARY" "$DESTINATION" 755
install_if_changed "$SOURCE_LIBRARY" "$DESTINATION_LIBRARY" 644

# Версия нужна клиенту: у копии вне бандла нет Info.plist, и без файла
# `voca-asr --version` всегда отвечал бы `dev`, а сравнить её с приложением
# было бы нельзя.
if [ -n "$VERSION" ]; then
  if [ "$(cat "$VERSION_FILE" 2>/dev/null || true)" = "$VERSION" ]; then
    info "уже установлено: $VERSION_FILE"
  else
    printf '%s\n' "$VERSION" > "$VERSION_FILE"
    chmod 644 "$VERSION_FILE"
    info "версия $VERSION: $VERSION_FILE"
  fi
else
  rm -f "$VERSION_FILE"
  warn "версия приложения не найдена: voca-asr --version покажет dev"
fi

# Проверка после установки: без библиотеки бинарник запускается и падает на
# загрузке, поэтому проверяется сам запуск, а не только наличие файла.
if ! "$DESTINATION" --version >/dev/null 2>&1; then
  fail "установленный движок не запускается. Проверьте $DESTINATION_LIBRARY и права на $LIB_DIR"
fi

info "готово: $DESTINATION"
if [ -n "$SOURCE_APP" ] && [ -d "$SOURCE_APP/Contents/Resources" ]; then
  MANIFESTS="$SOURCE_APP/Contents/Resources"
else
  MANIFESTS="/Applications/Voca.app/Contents/Resources"
fi
info "манифесты передаются флагом --manifests, например:"
printf '    voca-asr status --manifests "%s"\n' "$MANIFESTS"
