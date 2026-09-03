# Сторонние зависимости

Версии зафиксированы точными значениями в `apps/macos/project.yml`, разрешённые версии лежат в `apps/macos/Voca.xcodeproj/project.xcworkspace/xcshareddata/swiftpm/Package.resolved` под контролем версий. Сборка из свежего клона повторяет сборку автора.

## macOS-клиент

| Пакет | Версия | Лицензия | Зачем |
|---|---|---|---|
| [speech-swift](https://github.com/soniqo/speech-swift) | 0.0.27 | Apache-2.0 | локальное распознавание речи: Parakeet на Neural Engine, Qwen и потоковая модель на GPU через MLX |

Подключаются только продукты `ParakeetASR`, `NemotronStreamingASR` и `Qwen3ASR`. Продукт `AudioServer` и утилиты командной строки не подключаются: именно они тянут серверный стек Hummingbird с вебсокетами, MCP SDK и WhisperKit.

Транзитивных зависимостей много: разрешение графа даёт 39 пакетов, среди них swift-nio, hummingbird, async-http-client, TLS и WhisperKit. В бинарник они не попадают, и это проверяется по манглингу Swift-модулей, команда приведена в [adr/0002](adr/0002-speech-swift-and-macos-15.md). Полный список с ревизиями лежит в `Package.resolved` под контролем версий.

Остальное приложение построено на системных фреймворках Apple: SwiftUI, SwiftData, AVFoundation, CoreGraphics, CryptoKit, AppKit.

## Модель распознавания

Веса моделей лицензируются отдельно от библиотеки и отдельно друг от друга.

| Модель | Размер | Лицензия | Источник весов |
|---|---|---|---|
| Parakeet TDT 0.6B v3 | ~610 МБ | не объявлена конвертером, исходная модель под CC-BY-4.0 | [aufklarer/Parakeet-TDT-v3-CoreML-INT8-30s](https://huggingface.co/aufklarer/Parakeet-TDT-v3-CoreML-INT8-30s), исходная [nvidia/parakeet-tdt-0.6b-v3](https://huggingface.co/nvidia/parakeet-tdt-0.6b-v3) |
| Qwen3-ASR 0.6B | ~750 МБ | Apache-2.0 | [mlx-community/Qwen3-ASR-0.6B-5bit](https://huggingface.co/mlx-community/Qwen3-ASR-0.6B-5bit), исходная [Qwen/Qwen3-ASR-0.6B](https://huggingface.co/Qwen/Qwen3-ASR-0.6B) |
| Nemotron 3.5 ASR Streaming 0.6B | ~305 МБ | OpenMDW-1.1 | [aufklarer/Nemotron-3.5-ASR-Streaming-0.6B-MLX-5bit](https://huggingface.co/aufklarer/Nemotron-3.5-ASR-Streaming-0.6B-MLX-5bit), исходная `nvidia/nemotron-3.5-asr-streaming-0.6b` |

Первые две выбираются для диктовки, третья работает только при включённом живом вводе.

Все три допускают коммерческое использование. Модели NVIDIA требуют сохранять указание авторства, а OpenMDW-1.1 дополнительно требует сохранять текст своего уведомления при распространении весов. Voca распространяется исходниками и веса не перепаковывает: они загружаются на машину пользователя напрямую из HuggingFace, поэтому обязанность по их распространению на проект не ложится. Указание авторства приводится здесь и в `README.md`.

**Открытый вопрос по Parakeet.** Репозиторий с конвертацией не содержит карточки модели и не объявляет лицензию. Исходная модель NVIDIA распространяется под CC-BY-4.0, которая производные разрешает при указании авторства, поэтому использование выглядит правомерным, но формально лицензия конвертации не заявлена. До прояснения это открытый вопрос: либо конвертер объявит лицензию, либо стоит перейти на конвертацию с заявленной лицензией.

Контрольные суммы файлов каждой модели лежат в `apps/macos/Resources/*-manifest.json` и проверяются при каждой загрузке модели в память. Пересобираются скриптом `scripts/model-manifest.sh`.

## Инструменты сборки

| Инструмент | Зачем |
|---|---|
| Xcode 16 или новее | компилятор Swift и SDK |
| [XcodeGen](https://github.com/yonaskolb/XcodeGen) | генерация проекта Xcode из `project.yml` |

## Обновление зависимости

Изменение версии в `project.yml` и обновлённый `Package.resolved` входят в один коммит. После обновления проект собирается из чистого каталога сборки: закешированные артефакты пакета скрывают несовместимость с текущим компилятором, из-за чего однажды уже оказалось, что репозиторий не собирается на чистой машине. Разбор того случая лежит в [adr/0001-apple-silicon-only-and-fluidaudio-0-15.md](adr/0001-apple-silicon-only-and-fluidaudio-0-15.md).
