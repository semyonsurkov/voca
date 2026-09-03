#!/usr/bin/env bash
# Пересобирает контрольные суммы моделей распознавания из копий, лежащих на
# этой машине. Приложение сверяет загруженные файлы именно с этими манифестами
# и отказывается работать при расхождении.
#
#   ./scripts/model-manifest.sh              все модели
#   ./scripts/model-manifest.sh parakeet     только модель диктовки
#   ./scripts/model-manifest.sh qwen         только Qwen
#   ./scripts/model-manifest.sh nemotron     только модель живого ввода
#
# Первую копию новой модели скачать нечем: приложение не берёт модель без
# манифеста. Порядок такой: собрать отладочную конфигурацию, запустить её с
# VOCA_MODEL_MANIFEST_BOOTSTRAP=1, дождаться загрузки, затем снять манифест
# этим скриптом. Лазейка компилируется только в отладочной сборке.
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
RESOURCES="$REPO_ROOT/apps/macos/Resources"
SPEECH_CACHE="$HOME/Library/Caches/qwen3-speech/models"
FLUID_MODELS="$HOME/Library/Application Support/FluidAudio/Models"

WHICH="${1:-all}"

generate() {
  local name="$1" root="$2" relative="$3"
  local dir="$root/$relative"
  local output="$RESOURCES/$name-manifest.json"

  if [ ! -d "$dir" ]; then
    echo "Модель не найдена: $dir" >&2
    echo "Загрузите её (см. заголовок этого скрипта) и повторите." >&2
    return 1
  fi

  MODEL_DIR="$dir" MODEL_RELATIVE="$relative" MODEL_NAME="$name" OUTPUT="$output" python3 - <<'PYGEN'
import hashlib, json, os, pathlib

root = pathlib.Path(os.environ["MODEL_DIR"]).resolve()
files = {}
for path in sorted(root.rglob("*")):
    # Точечные служебные файлы в манифест не попадают: они не часть модели,
    # и попав туда сделали бы проверку невыполнимой на чужой машине.
    if not path.is_file() or path.name.startswith("."):
        continue
    digest = hashlib.sha256()
    with open(path, "rb") as handle:
        for chunk in iter(lambda: handle.read(1 << 20), b""):
            digest.update(chunk)
    files[str(path.relative_to(root))] = digest.hexdigest()

manifest = {
    # Имя, которым модель называют в скрипте и документации.
    "model": os.environ["MODEL_NAME"],
    # Хвост пути от каталога моделей. Именно он сверяется с проверяемым
    # каталогом, потому что у моделей путь вложенный.
    "directory": os.environ["MODEL_RELATIVE"],
    "algorithm": "sha256",
    "files": files,
}
output = pathlib.Path(os.environ["OUTPUT"])
output.parent.mkdir(parents=True, exist_ok=True)
output.write_text(json.dumps(manifest, indent=2, sort_keys=True, ensure_ascii=False) + "\n")
print(f"{len(files)} файлов записано в {output.name}")
PYGEN
}

case "$WHICH" in
  parakeet) generate parakeet "$SPEECH_CACHE" "aufklarer/Parakeet-TDT-v3-CoreML-INT8-30s" ;;
  qwen)     generate qwen "$SPEECH_CACHE" "mlx-community/Qwen3-ASR-0.6B-5bit" ;;
  nemotron) generate nemotron "$FLUID_MODELS" "nemotron-multilingual/multilingual/1120ms" ;;
  all)
    generate parakeet "$SPEECH_CACHE" "aufklarer/Parakeet-TDT-v3-CoreML-INT8-30s"
    generate qwen "$SPEECH_CACHE" "mlx-community/Qwen3-ASR-0.6B-5bit"
    generate nemotron "$FLUID_MODELS" "nemotron-multilingual/multilingual/1120ms"
    ;;
  *) echo "Неизвестная модель '$WHICH'. Допустимые: parakeet, qwen, nemotron, all" >&2; exit 1 ;;
esac
