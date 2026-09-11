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
TOOL="$DERIVED_DATA/Build/Products/Debug/voca-benchmark"
SET_DIR="${VOCA_BENCHMARK_SET:-$REPO_ROOT/benchmark/recordings}"

fail() { printf '\033[31mОшибка:\033[0m %s\n' "$1" >&2; exit 1; }
info() { printf '\033[36m==>\033[0m %s\n' "$1"; }

[ -d "$SET_DIR" ] || fail "каталог набора не найден: $SET_DIR"

MODELS=("$@")
[ ${#MODELS[@]} -eq 0 ] && MODELS=(gigaam parakeet qwen)

info "собираю инструмент замера"
( cd "$APP_DIR" && xcodegen generate >/dev/null )
( cd "$APP_DIR" && xcodebuild \
    -project Voca.xcodeproj \
    -scheme VocaBenchmark \
    -configuration Debug \
    -derivedDataPath "$DERIVED_DATA" \
    ARCHS=arm64 \
    ONLY_ACTIVE_ARCH=YES \
    -skipPackagePluginValidation \
    build >/dev/null ) || fail "инструмент замера не собрался"

[ -x "$TOOL" ] || fail "сборка прошла, но инструмент не найден: $TOOL"

info "прогон: ${MODELS[*]}"
"$TOOL" "$SET_DIR" "${MODELS[@]}"
