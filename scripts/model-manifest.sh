#!/usr/bin/env bash
# Пересобирает контрольные суммы локальных моделей распознавания из копий,
# лежащих на этой машине.
#
# Запускать после того, как модель обновилась и новая версия проверена:
# приложение сверяет загруженные файлы именно с этими манифестами и
# отказывается работать при расхождении.
#
#   ./scripts/model-manifest.sh            обе модели
#   ./scripts/model-manifest.sh parakeet   только пакетную
#   ./scripts/model-manifest.sh nemotron   только потоковую, для живого ввода
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
MODELS_ROOT="$HOME/Library/Application Support/FluidAudio/Models"
RESOURCES="$REPO_ROOT/apps/macos/Resources"

WHICH="${1:-all}"

generate() {
  local name="$1" relative="$2"
  local dir="$MODELS_ROOT/$relative"
  local output="$RESOURCES/$name-manifest.json"

  if [ ! -d "$dir" ]; then
    echo "Модель не найдена: $dir" >&2
    echo "Запустите приложение, дождитесь загрузки этой модели и повторите." >&2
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
    # Имя, которым модель называют в скрипте и документации: у потоковой
    # последний каталог зовётся «1120ms», и такое имя в ошибке бесполезно.
    "model": os.environ["MODEL_NAME"],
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
  parakeet) generate parakeet "parakeet-tdt-0.6b-v3" ;;
  nemotron) generate nemotron "nemotron-multilingual/multilingual/1120ms" ;;
  all)
    generate parakeet "parakeet-tdt-0.6b-v3"
    generate nemotron "nemotron-multilingual/multilingual/1120ms"
    ;;
  *) echo "Неизвестная модель '$WHICH'. Допустимые: parakeet, nemotron, all" >&2; exit 1 ;;
esac
