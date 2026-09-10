#!/usr/bin/env bash
# Сборка macOS-клиента Voca из исходников.
#
# По умолчанию собирается конфигурация ReleaseOffline: распознавание идёт
# локальной моделью, внешние провайдеры в неё не компилируются.
# Полная инструкция по установке: docs/install.md
set -euo pipefail

CONFIGURATION="${1:-ReleaseOffline}"
REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP_DIR="$REPO_ROOT/apps/macos"
DERIVED_DATA="$APP_DIR/build"
PRODUCT="$DERIVED_DATA/Build/Products/$CONFIGURATION/Voca.app"

fail() { printf '\033[31mОшибка:\033[0m %s\n' "$1" >&2; exit 1; }
info() { printf '\033[36m==>\033[0m %s\n' "$1"; }
warn() { printf '\033[33mВнимание:\033[0m %s\n' "$1" >&2; }

case "$CONFIGURATION" in
  ReleaseOffline|Release|Debug) ;;
  *) fail "неизвестная конфигурация '$CONFIGURATION'. Допустимые: ReleaseOffline, Release, Debug" ;;
esac

# --- Предусловия -------------------------------------------------------------

[ "$(uname -s)" = "Darwin" ] || fail "сборка возможна только на macOS"
# uname под Rosetta врёт про x86_64 даже на M-серии, поэтому решает
# аппаратный флаг, а не разрядность текущего процесса.
[ "$(sysctl -n hw.optional.arm64 2>/dev/null)" = "1" ] || fail "нужен Mac на Apple Silicon: распознавание считается на Neural Engine, а зависимость FluidAudio не собирается под x86_64"

# Порог системы проверяется здесь, а не только компилятором: сообщение
# xcodebuild про неподдерживаемую цель развёртывания читается плохо.
MACOS_MAJOR="$(sw_vers -productVersion | cut -d. -f1)"
[ "$MACOS_MAJOR" -ge 15 ] 2>/dev/null || fail "нужна macOS 15 Sequoia или новее, у вас $(sw_vers -productVersion). Распознавание держит кеш на Neural Engine между шагами вывода, и ниже Sequoia библиотека не работает"

command -v xcodebuild >/dev/null 2>&1 || fail "не найден xcodebuild. Установите Xcode из App Store и запустите его один раз, чтобы принять лицензию"

XCODE_PATH="$(xcode-select -p 2>/dev/null || true)"
case "$XCODE_PATH" in
  *CommandLineTools*) fail "xcode-select указывает на Command Line Tools, а нужен полный Xcode. Выполните: sudo xcode-select -s /Applications/Xcode.app/Contents/Developer" ;;
  "") fail "Xcode не выбран. Выполните: sudo xcode-select -s /Applications/Xcode.app/Contents/Developer" ;;
esac

# Наличия бинарника мало: при непринятой лицензии он есть, а сборка падает
# уже после генерации проекта с системным текстом вместо понятной подсказки.
xcodebuild -version >/dev/null 2>&1 || fail "Xcode не готов к работе. Выполните: sudo xcodebuild -license accept"

# MLX компилирует шейдеры Metal, а компонент с их компилятором в Xcode не
# входит и ставится отдельно.
xcrun --find metal >/dev/null 2>&1 || fail "не найден компилятор Metal. Выполните: xcodebuild -downloadComponent MetalToolchain"

command -v xcodegen >/dev/null 2>&1 || fail "не найден xcodegen. Установите: brew install xcodegen"

# --- Рантайм GigaAM ------------------------------------------------------------

# onnxruntime не коммитится в репозиторий, чтобы 42 МБ бинарной библиотеки не
# раздували каждый клон и дифф. Версия и сумма закреплены в этом скрипте,
# на шаге подготовки дерева перед сборкой.
ONNXRUNTIME_VERSION="1.30.0"
ONNXRUNTIME_SHA256="6ebb5062a934537c352937821f9fe9718e7de1a2db1122a93dd363ffd53a7012"
# Сумма самой библиотеки, а не архива: распакованный файл живёт в дереве
# сборки долго, и подменить его после первой загрузки проще, чем архив.
ONNXRUNTIME_LIB_SHA256="bcc9110f9d638a119de2db7afb3ba9a1da8085f0cb3401e1c48ae1caf450b6fa"
ONNXRUNTIME_URL="https://github.com/microsoft/onnxruntime/releases/download/v${ONNXRUNTIME_VERSION}/onnxruntime-osx-arm64-${ONNXRUNTIME_VERSION}.tgz"
VENDOR_DIR="$APP_DIR/vendor/onnxruntime"
VENDOR_LIB="$VENDOR_DIR/lib/libonnxruntime.${ONNXRUNTIME_VERSION}.dylib"

# Сверяет библиотеку в дереве сборки с закреплённой суммой.
verify_onnxruntime_lib() {
  local actual
  actual="$(shasum -a 256 "$VENDOR_LIB" | awk '{print $1}')"
  [ "$actual" = "$ONNXRUNTIME_LIB_SHA256" ] && return 0
  rm -rf "$VENDOR_DIR"
  fail "библиотека onnxruntime в vendor/ не совпала с закреплённой суммой (ожидалась $ONNXRUNTIME_LIB_SHA256, получена $actual). Каталог удалён, повторите сборку"
}

ensure_onnxruntime() {
  # Сверка идёт на каждой сборке, а не только при первой загрузке: файл лежит
  # в дереве между сборками, и выход по одному его наличию означал бы, что
  # подменённую библиотеку никто больше не проверит.
  if [ -f "$VENDOR_LIB" ]; then
    verify_onnxruntime_lib
    return 0
  fi

  local cache="$DERIVED_DATA/onnxruntime-${ONNXRUNTIME_VERSION}.tgz"
  mkdir -p "$DERIVED_DATA"

  if [ ! -f "$cache" ]; then
    info "скачиваю onnxruntime $ONNXRUNTIME_VERSION (arm64, ~42 МБ)"
    curl -fSL --retry 3 -o "$cache" "$ONNXRUNTIME_URL" \
      || fail "не удалось скачать onnxruntime. Без сети положите архив вручную в $cache (версия $ONNXRUNTIME_VERSION, sha256 $ONNXRUNTIME_SHA256) и повторите сборку"
  fi

  local actual
  actual="$(shasum -a 256 "$cache" | awk '{print $1}')"
  if [ "$actual" != "$ONNXRUNTIME_SHA256" ]; then
    rm -f "$cache"
    fail "контрольная сумма onnxruntime не совпала (ожидалась $ONNXRUNTIME_SHA256, получена $actual). Архив удалён, скачайте заново"
  fi

  # Число ведущих компонентов пути в архиве не гарантировано между версиями:
  # у 1.30.0 внутри "./onnxruntime-osx-.../", и один "." уже сбивал
  # --strip-components. Раскладка распаковывает архив как есть во временный
  # каталог и ищет lib/include по имени, это устойчивее к вложенности архива.
  local stage="$DERIVED_DATA/onnxruntime-stage"
  rm -rf "$stage"; mkdir -p "$stage"
  tar -xzf "$cache" -C "$stage"

  local found_lib found_include found_license
  found_lib="$(find "$stage" -type d -name lib -print -quit)"
  found_include="$(find "$stage" -type d -name include -print -quit)"
  found_license="$(find "$stage" -type f -name LICENSE -print -quit)"
  [ -n "$found_lib" ] && [ -n "$found_include" ] \
    || fail "распаковал onnxruntime, но не нашёл lib/ и include/ в архиве версии $ONNXRUNTIME_VERSION. Структура релиза изменилась, проверьте вручную"

  # Готовый каталог собирается отдельно и переносится в VENDOR_DIR одним mv:
  # обрыв сборки посреди копирования не должен оставить на месте усечённую
  # библиотеку, которую следующий запуск примет за готовую по одному только
  # наличию файла.
  local built="$DERIVED_DATA/onnxruntime-built"
  rm -rf "$built"; mkdir -p "$built/lib"
  # В lib/ архива вместе с библиотекой лежат dSYM с отладочными символами,
  # cmake/ и pkgconfig/, которые для линковки не нужны. Сам архив вдобавок
  # везёт libonnxruntime.dylib отдельной полной копией на 44 МБ, поэтому
  # берётся только версионированный файл, а оба алиаса (libonnxruntime.dylib
  # для линковки и libonnxruntime.1.dylib из install name) кладутся симлинками.
  cp "$found_lib/libonnxruntime.${ONNXRUNTIME_VERSION}.dylib" "$built/lib/" \
    || fail "в lib/ архива нет libonnxruntime.${ONNXRUNTIME_VERSION}.dylib. Проверьте, что версия $ONNXRUNTIME_VERSION действительно называет библиотеку так"
  ( cd "$built/lib" \
      && ln -s "libonnxruntime.${ONNXRUNTIME_VERSION}.dylib" "libonnxruntime.1.dylib" \
      && ln -s "libonnxruntime.${ONNXRUNTIME_VERSION}.dylib" "libonnxruntime.dylib" )
  cp -R "$found_include" "$built/include"
  [ -n "$found_license" ] && cp "$found_license" "$built/LICENSE"
  rm -rf "$stage"

  [ -f "$built/lib/libonnxruntime.${ONNXRUNTIME_VERSION}.dylib" ] \
    || fail "распаковал onnxruntime, но не нашёл libonnxruntime.${ONNXRUNTIME_VERSION}.dylib в lib/. Проверьте, что версия $ONNXRUNTIME_VERSION действительно называет библиотеку так"

  mkdir -p "$(dirname "$VENDOR_DIR")"
  rm -rf "$VENDOR_DIR"
  mv "$built" "$VENDOR_DIR"
  verify_onnxruntime_lib
}

ensure_onnxruntime

# --- Подпись -----------------------------------------------------------------

SECRETS="$APP_DIR/Secrets.xcconfig"
if [ ! -f "$SECRETS" ]; then
  info "Secrets.xcconfig не найден, создаю из шаблона"
  cp "$APP_DIR/Secrets.xcconfig.template" "$SECRETS"
fi

# Имя сертификата содержит пробелы, поэтому режется только обрамление и
# комментарий xcconfig, а не всё подряд.
SIGN_IDENTITY="$(sed -n 's|^[[:space:]]*VOCA_SIGN_IDENTITY[[:space:]]*=[[:space:]]*||p' "$SECRETS" \
  | tail -1 \
  | sed -e 's|//.*$||' -e 's|[[:space:]]*$||')"
if [ -z "$SIGN_IDENTITY" ] || [ "$SIGN_IDENTITY" = "-" ]; then
  warn "сборка подписывается ad-hoc. macOS привязывает разрешения Универсального доступа и Мониторинга ввода к подписи, поэтому после каждой пересборки их придётся выдавать заново."
  warn "как завести постоянный самоподписанный сертификат, описано в docs/install.md, раздел «Завести постоянную подпись»."
# find-identity, а не find-certificate: сертификат без закрытого ключа
# проверку наличия проходит, а подписать им нельзя, и xcodebuild падает позже
# с невнятным «No signing certificate found». Вывод читается в переменную, а не
# через конвейер: под pipefail ранний выход grep даёт ложный отказ. Имя
# сравнивается вместе с кавычками, иначе «Voca» сойдётся с «Voca Dev Signing».
else
  SIGNING_IDENTITIES="$(security find-identity -v -p codesigning 2>/dev/null || true)"
fi

if [ -n "${SIGNING_IDENTITIES+x}" ]; then
  case "$SIGNING_IDENTITIES" in
    *"\"$SIGN_IDENTITY\""*) info "подпись сертификатом '$SIGN_IDENTITY'" ;;
    *)
      fail "идентичность '$SIGN_IDENTITY' из Secrets.xcconfig не годится для подписи: сертификат не найден или к нему нет закрытого ключа. Создайте его по docs/install.md или поставьте значение '-' для ad-hoc подписи" ;;
  esac
fi

# --- Сборка ------------------------------------------------------------------

info "генерирую проект Xcode"
( cd "$APP_DIR" && xcodegen generate )

# ARCHS передаётся аргументом, а не только через project.yml: настройки проекта
# не доходят до таргетов SPM, и срез x86_64 ломает сборку FluidAudio.
#
# -skipPackagePluginValidation: mlx-swift везёт build-плагин CudaBuild, и без
# флага Xcode останавливает сборку до того, как человек доверит плагин вручную.
# Плагин принадлежит ml-explore, версия пакета закреплена точно. Разбор в
# docs/adr/0002.
info "собираю конфигурацию $CONFIGURATION"
( cd "$APP_DIR" && xcodebuild \
    -project Voca.xcodeproj \
    -scheme Voca \
    -configuration "$CONFIGURATION" \
    -derivedDataPath "$DERIVED_DATA" \
    ARCHS=arm64 \
    ONLY_ACTIVE_ARCH=YES \
    -skipPackagePluginValidation \
    build )

[ -d "$PRODUCT" ] || fail "сборка прошла, но приложение не найдено по пути $PRODUCT"

# Без манифеста приложение не может проверить модель распознавания и
# отказывается работать, поэтому дефект ловится здесь, а не у человека.
for manifest in parakeet qwen nemotron; do
  [ -f "$PRODUCT/Contents/Resources/$manifest-manifest.json" ] || fail "в собранном приложении нет $manifest-manifest.json: проверьте каталог apps/macos/Resources"
done

# --- Итог --------------------------------------------------------------------

printf '\n'
info "готово: $PRODUCT"
if [ "$CONFIGURATION" = "ReleaseOffline" ]; then
  info "проверить, что онлайн-провайдеров в сборке нет:"
  printf '    strings -a "%s/Contents/MacOS/Voca" | grep -E "api\\.groq\\.com|api\\.openai\\.com|openrouter\\.ai"\n' "$PRODUCT"
fi
# Именно с удалением: cp -R поверх существующего бандла сливает каталоги,
# внутри остаются файлы прежней сборки, и подпись перестаёт сходиться с
# содержимым.
info "установить или обновить:"
printf '    rm -rf /Applications/Voca.app && ditto "%s" /Applications/Voca.app\n' "$PRODUCT"
