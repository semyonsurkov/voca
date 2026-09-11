#!/usr/bin/env bash
# Подготовка рантайма GigaAM: библиотека onnxruntime в дереве сборки.
#
# Отдельным файлом, потому что цель замера линкует ту же библиотеку, и вторая
# сборочная тропа мимо сверки суммы означала бы, что подменённую библиотеку
# соберут и загрузят молча. Подключается через source, требует объявленных
# APP_DIR, DERIVED_DATA и функций fail и info.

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

