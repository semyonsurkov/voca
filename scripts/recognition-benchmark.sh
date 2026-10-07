#!/usr/bin/env bash
# Замер качества распознавания на собственных записях.
#
#   ./scripts/recognition-benchmark.sh                     все модели на наборе по умолчанию
#   ./scripts/recognition-benchmark.sh gigaam parakeet     только названные модели
#   VOCA_BENCHMARK_SET=/путь ./scripts/recognition-benchmark.sh
#
# Набор лежит в benchmark/recordings: рядом с каждым `имя.wav` файл `имя.txt`
# с эталонной расшифровкой. Сравнение идёт по словам без пунктуации и регистра,
# потому что знаки модели ставят по-разному, и метрика по словам мерила бы
# оформление вместо сказанного.
#
# Чтобы числа были основанием для выбора модели по умолчанию, набор должен
# покрывать условия, в которых приложением пользуются: короткие фразы и
# длинные, чистый русский и русский с латинскими терминами, встроенный
# микрофон и гарнитура. На одной чистой записи все модели дают одинаковый
# ноль, и выбирать по такому замеру нечего.
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP_DIR="$REPO_ROOT/apps/macos"
DERIVED_DATA="$APP_DIR/build"
# Release, а не Debug: в Debug наш собственный декодер GigaAM компилируется
# без оптимизаций, тогда как у Parakeet вычисления уходят в CoreML, а у Qwen
# в ядра Metal, которым это почти безразлично. На Debug сравнение скорости
# получалось нечестным, а числа не описывали то, что собирается людям.
CONFIGURATION="${VOCA_BENCHMARK_CONFIG:-Release}"
TOOL="$DERIVED_DATA/Build/Products/$CONFIGURATION/voca-benchmark"
SET_DIR="${VOCA_BENCHMARK_SET:-$REPO_ROOT/benchmark/recordings}"

fail() { printf '\033[31mОшибка:\033[0m %s\n' "$1" >&2; exit 1; }
info() { printf '\033[36m==>\033[0m %s\n' "$1"; }

[ -d "$SET_DIR" ] || fail "каталог набора не найден: $SET_DIR"

# Цель замера линкует ту же библиотеку, что и приложение, поэтому и готовится
# она тем же кодом: вторая сборочная тропа мимо сверки суммы означала бы, что
# подменённую библиотеку соберут и загрузят молча.
# shellcheck source=lib/onnxruntime.sh
. "$REPO_ROOT/scripts/lib/onnxruntime.sh"
ensure_onnxruntime
# shellcheck source=lib/signing.sh
. "$REPO_ROOT/scripts/lib/signing.sh"
ensure_signing_config

MODELS=("$@")
[ ${#MODELS[@]} -eq 0 ] && MODELS=(gigaam parakeet qwen)

BUILD_LOG="$DERIVED_DATA/benchmark-build.log"
info "собираю инструмент замера ($CONFIGURATION)"
mkdir -p "$DERIVED_DATA"
( cd "$APP_DIR" && xcodegen generate >/dev/null )
( cd "$APP_DIR" && xcodebuild \
    -project Voca.xcodeproj \
    -scheme VocaBenchmark \
    -configuration "$CONFIGURATION" \
    -derivedDataPath "$DERIVED_DATA" \
    ARCHS=arm64 \
    ONLY_ACTIVE_ARCH=YES \
    -skipPackagePluginValidation \
    build >"$BUILD_LOG" 2>&1 ) || fail "инструмент замера не собрался, журнал: $BUILD_LOG"

[ -x "$TOOL" ] || fail "сборка прошла, но инструмент не найден: $TOOL"

info "прогон: ${MODELS[*]}"
"$TOOL" "$SET_DIR" "${MODELS[@]}"
