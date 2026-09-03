#!/usr/bin/env bash
# Пересобирает контрольные суммы модели распознавания из локальной копии.
#
# Запускать после того, как модель обновилась и новая версия проверена:
# приложение сверяет загруженные файлы именно с этим манифестом и отказывается
# работать при расхождении.
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
MODEL_DIR="$HOME/Library/Application Support/FluidAudio/Models/parakeet-tdt-0.6b-v3"
OUTPUT="$REPO_ROOT/apps/macos/Resources/parakeet-manifest.json"

[ -d "$MODEL_DIR" ] || { echo "Модель не найдена: $MODEL_DIR" >&2; exit 1; }

MODEL_DIR="$MODEL_DIR" OUTPUT="$OUTPUT" python3 - <<'PY'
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
    "model": root.name,
    "algorithm": "sha256",
    "files": files,
}
output = pathlib.Path(os.environ["OUTPUT"])
output.parent.mkdir(parents=True, exist_ok=True)
output.write_text(json.dumps(manifest, indent=2, sort_keys=True, ensure_ascii=False) + "\n")
print(f"{len(files)} файлов записано в {output}")
PY
