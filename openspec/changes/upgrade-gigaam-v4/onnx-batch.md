# Пакетный экспорт GigaAM-v4

Проверка проведена отдельно от рабочего дерева Voca на Apple Silicon. Веса и графы в git не добавляются.

## Источники

- [Код GigaAM](https://github.com/salute-developers/GigaAM/tree/e9bbf2e773eedd217c6f0d3b89b9728c41332b7d), ревизия `e9bbf2e773eedd217c6f0d3b89b9728c41332b7d` под MIT.
- [Исходные веса и словари](https://huggingface.co/ai-sage/GigaAM-v4/tree/9fe3ebf50c9e0cce5eed60d546938632238b6a96), ревизия RNN-T `9fe3ebf50c9e0cce5eed60d546938632238b6a96` под MIT. Загружаются как данные через `safetensors`, без `trust_remote_code`.

| Файл | SHA-256 |
| --- | --- |
| `config.json` | `05bc09964ee47e29c1e926ef01d70978e3d686d102f1ca0324067bead88682ca` |
| `model.safetensors` | `2c38690c38edbd9dfc2190f1a2dacdcfbea2a692078457fc145a6034c031840a` |
| `e2e_tokenizer.model` | `f547bcb38e071694ef1ddb25d9d40c86b4ab88cd0b16ab9fd52f27dd52c48e39` |
| `raw_tokenizer.model` | `dcbe2598d1b374065091832970593a06065d498a43fbb1787de73e180d0556bc` |

## Как повторить

В отдельном каталоге собрать окружение с CPython 3.12.13 и установить пакет GigaAM из указанной ревизии. Версии инструментов в проверенном окружении: `torch==2.10.0`, `torchaudio==2.10.0`, `safetensors==0.7.0`, `onnx==1.19.1`, `onnxruntime==1.23.2`, `hydra-core==1.3.8`, `omegaconf==2.3.1`, `sentencepiece==0.2.3`, `numpy==2.5.5`. Положить четыре файла из указанной ревизии Hugging Face в текущий каталог и проверить суммы.

```python
import json
from pathlib import Path

import torch
from gigaam.model import GigaAMDualASR
from gigaam.onnx_utils import infer_onnx, load_onnx
from omegaconf import OmegaConf
from safetensors.torch import load_file

cfg = OmegaConf.create(json.loads(Path("config.json").read_text())["cfg"])
cfg.model_name = "v4_rnnt"
cfg.encoder_autocast_dtype = "float32"
for decoding in cfg.decodings.values():
    decoding.model_path = str(Path(decoding.model_path).resolve())

model = GigaAMDualASR(cfg).eval()
weights = load_file("model.safetensors", device="cpu")
model.load_state_dict({key.removeprefix("model."): value for key, value in weights.items()})
del weights
torch.set_num_threads(4)

with torch.inference_mode():
    model.to_onnx(Path("onnx"))
    sessions, exported_cfg = load_onnx(
        "onnx", "v4_rnnt", provider="CPUExecutionProvider", num_threads=4
    )
    for path in ("ru.wav", "en.wav", "mixed.wav"):
        reference = model.transcribe(path)["e2e"].text
        exported = infer_onnx([path], exported_cfg, sessions, progress=False)["e2e"][0]
        assert reference == exported, (path, reference, exported)
        print(path, exported)
```

Поле `model_name` в конфигурации Hugging Face содержит `rnnt`. Явное значение `v4_rnnt` включает ветку пакетного экспорта с двумя графами в закреплённой версии GigaAM.

## Контракт графов и результаты

- Энкодер: `audio_signal` FP32 `[batch, 64, frames]` и `length` Int64 `[batch]`. Выходы идут в порядке `encoded_len` Int64 `[batch]`, `head_outputs` FP32 `[2, batch, frames, 320]`.
- Декодер `advance`: `projected` и `lengths` принимают выходы энкодера в обратном порядке. Выход `tokens` Int64 `[steps, heads, batch]`, индекс E2E задаётся порядком `onnx_fc` в экспортированном YAML. `-1` пропускается при декодировании.
- В проверенном экспорте SHA-256 энкодера `39aab161988e6aada5f7b5b6c26a883d735bd6556d329a263a02fdfc1d42a590`, декодера `d992302d83f03367202d4200cbdf2f74e65cb36d1e553f5ce330e73f26949b45`. Для выпуска суммы следует считать на окончательных артефактах.
- Энкодер FP32 занимает около 909 МиБ, декодер около 12 МиБ. Этот экспорт служит эталоном для сравнения с INT8.
- Оба графа прошли связанный прогон синтетических признаков `[1, 64, 100]` на библиотеке ONNX Runtime 1.30.0 из Voca. Контрольная сумма библиотеки совпала с `scripts/lib/onnxruntime.sh`. Текстовый паритет ниже проверен отдельно на ONNX Runtime 1.23.2, который использует эталонный Python-инференс Сбера.

| Локальный синтетический WAV, моно 16 кГц | Результат E2E, совпавший с исходной моделью |
| --- | --- |
| `ru.wav`, Milena: «Проверь, пожалуйста, диктовку на русском. Текст должен появиться после окончания записи.» | Проверь, пожалуйста, диктовку на русском. Текст должен появиться после окончания записи. |
| `en.wav`, Samantha: «Please check the English transcription. Did the last sentence end with a question mark?» | Please check the English transcription. Did the last sentence end with a question mark? |
| `mixed.wav`, Milena: «Обнови React и проверь, что GitHub Actions запускает TypeScript тесты.» | Обнови реакт и проверь, что GitHub Actions запускает тайпскрипт тесты. |

Совпадение с исходной моделью проверяет экспорт. Качество на реальной диктовке и написание англоязычных терминов проверяются отдельно перед выпуском.

После подключения Swift-распознавателя его прямой прогон через ONNX Runtime 1.30.0 повторил все три результата. Дополнительно короткая фраза «Проверка.» распознана целиком, запись из шести повторов русской фразы возвращает все шесть повторов, а секунда цифровой тишины даёт пустой результат.
