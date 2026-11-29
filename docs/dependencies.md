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
| Parakeet TDT 0.6B v3 | ~610 МБ | CC-BY-4.0 (см. «Лицензия конвертации Parakeet» ниже) | [aufklarer/Parakeet-TDT-v3-CoreML-INT8-30s](https://huggingface.co/aufklarer/Parakeet-TDT-v3-CoreML-INT8-30s), исходная [nvidia/parakeet-tdt-0.6b-v3](https://huggingface.co/nvidia/parakeet-tdt-0.6b-v3) |
| Qwen3-ASR 0.6B | ~750 МБ | Apache-2.0 | [mlx-community/Qwen3-ASR-0.6B-5bit](https://huggingface.co/mlx-community/Qwen3-ASR-0.6B-5bit), исходная [Qwen/Qwen3-ASR-0.6B](https://huggingface.co/Qwen/Qwen3-ASR-0.6B) |
| Nemotron 3.5 ASR Streaming 0.6B | ~540 МБ | OpenMDW-1.1 | [aufklarer/Nemotron-3.5-ASR-Streaming-0.6B-MLX-5bit](https://huggingface.co/aufklarer/Nemotron-3.5-ASR-Streaming-0.6B-MLX-5bit), исходная `nvidia/nemotron-3.5-asr-streaming-0.6b` |
| GigaAM v3 (`v3_e2e_rnnt`) | ~204 МБ | MIT (см. «Лицензия конвертации GigaAM» ниже) | конвертация в ONNX int8 [moznoazachem/giga-pisar-cli, релиз v1.0](https://github.com/moznoazachem/giga-pisar-cli/releases/download/v1.0/gigaam-v3-onnx-int8.tar.gz), исходная [salute-developers/GigaAM](https://github.com/salute-developers/GigaAM) (SberDevices, MIT) |

Parakeet, Qwen и GigaAM выбираются для диктовки, Nemotron работает только при включённом живом вводе. GigaAM в живом вводе не участвует: модель батчевая, потокового API не даёт.

Все четыре допускают коммерческое использование. Модели NVIDIA требуют сохранять указание авторства, OpenMDW-1.1 дополнительно требует сохранять текст своего уведомления при распространении весов, MIT требует сохранять уведомление о копирайте в копиях. Voca распространяется исходниками и веса не перепаковывает: они загружаются на машину пользователя напрямую из HuggingFace и GitHub Releases, поэтому обязанности по их распространению на проект не ложатся. Указание авторства приводится здесь и в `README.md`.

**Лицензия конвертации Parakeet.** Репозиторий `-30s`, из которого грузит Voca, по-прежнему без карточки модели и без лицензии (проверено 01.10.2026). Вопрос считается закрытым по двум основаниям. Исходная модель NVIDIA распространяется под CC-BY-4.0, а квантование в INT8 и упаковка в CoreML механические и собственного вклада, требующего отдельной лицензии, не несут, так что права на веса определяет лицензия исходника. Тот же автор, сопровождающий `speech-swift`, выкладывает соседнюю сборку [aufklarer/Parakeet-TDT-v3-CoreML-INT8](https://huggingface.co/aufklarer/Parakeet-TDT-v3-CoreML-INT8) того же формата с явной CC-BY-4.0 в карточке, и отсутствие карточки у варианта `-30s` выглядит упущением автора. При распространении CC-BY-4.0 требует указать авторство, лицензию и факт изменений; Voca веса не распространяет, а авторство NVIDIA всё равно приведено здесь и в `README.md`.

**Лицензия конвертации GigaAM.** Сборка ONNX int8 лежит в релизе репозитория `moznoazachem/giga-pisar-cli`, где файла `LICENSE` нет, и GitHub отдаёт его лицензию как `NOASSERTION`. Вопрос закрыт тем же доводом, что и по Parakeet: исходные веса `salute-developers/GigaAM` распространяются под MIT, а экспорт в ONNX и квантование в int8 механические и собственного вклада, требующего отдельной лицензии, не несут, поэтому права на веса определяет MIT исходника. Сборку Voca загружает на машину пользователя и не перераспространяет, так что обязанность MIT сохранять уведомление в копиях на проект не ложится. Если конвертер когда-нибудь объявит иную лицензию, запасной путь есть: собственный ONNX-экспорт из исходных весов.

Контрольные суммы файлов каждой модели лежат в `apps/macos/Resources/*-manifest.json` и проверяются при каждой загрузке модели в память. Пересобираются скриптом `scripts/model-manifest.sh`.

## Рантайм GigaAM (вне speech-swift)

`speech-swift` не экспортирует GigaAM, поэтому инференс для неё написан свой, поверх C API onnxruntime напрямую. Декодер, признаки и токенизатор перенесены из открытого проекта «Писарь» (см. `docs/adr/materials/add-gigaam-recognition/design.md`).

| Компонент | Версия | Лицензия | Источник |
|---|---|---|---|
| onnxruntime (`libonnxruntime.dylib`, arm64) | 1.30.0 | MIT | [microsoft/onnxruntime, релиз v1.30.0](https://github.com/microsoft/onnxruntime/releases/download/v1.30.0/onnxruntime-osx-arm64-1.30.0.tgz) |
| Код декодера GigaAM (`Ort.swift`, `Recognizer.swift`, `Features.swift`, `Tokenizer.swift`, `Audio.swift`) | не версионируется | MIT | [moznoazachem/giga-pisar](https://github.com/moznoazachem/giga-pisar), уведомление об авторстве сохранено в перенесённых файлах |

Библиотека не коммитится в репозиторий: `scripts/build-macos.sh` качает её в `apps/macos/vendor/` с проверкой контрольной суммы, версия и сумма закреплены в самом скрипте.

## Инструменты сборки

| Инструмент | Зачем |
|---|---|
| Xcode 16 или новее | компилятор Swift и SDK |
| [XcodeGen](https://github.com/yonaskolb/XcodeGen) | генерация проекта Xcode из `project.yml` |

## Обновление зависимости

Изменение версии в `project.yml` и обновлённый `Package.resolved` входят в один коммит. После обновления проект собирается из чистого каталога сборки: закешированные артефакты пакета скрывают несовместимость с текущим компилятором, из-за чего однажды уже оказалось, что репозиторий не собирается на чистой машине. Разбор того случая лежит в [adr/0001-apple-silicon-only-and-fluidaudio-0-15.md](adr/0001-apple-silicon-only-and-fluidaudio-0-15.md).
