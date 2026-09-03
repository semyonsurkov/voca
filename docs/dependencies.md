# Сторонние зависимости

Версии зафиксированы точными значениями в `apps/macos/project.yml`, разрешённые версии лежат в `apps/macos/Voca.xcodeproj/project.xcworkspace/xcshareddata/swiftpm/Package.resolved` под контролем версий. Сборка из свежего клона повторяет сборку автора.

## macOS-клиент

| Пакет | Версия | Лицензия | Зачем |
|---|---|---|---|
| [FluidAudio](https://github.com/FluidInference/FluidAudio) | 0.15.6 | Apache-2.0 | локальное распознавание речи моделью Parakeet на Neural Engine |

Транзитивных зависимостей у FluidAudio нет, весь список пакетов сборки состоит из одной позиции.

Остальное приложение построено на системных фреймворках Apple: SwiftUI, SwiftData, AVFoundation, CoreGraphics, CryptoKit, AppKit.

## Модель распознавания

| Модель | Размер | Источник |
|---|---|---|
| parakeet-tdt-0.6b-v3 | ~460 МБ | загружается FluidAudio при первом обращении к диктовке |
| nemotron-multilingual | ~630 МБ | загружается при включении живого ввода, настройка выключена по умолчанию |

Контрольные суммы файлов лежат в `apps/macos/Resources/parakeet-manifest.json` и `nemotron-manifest.json`, проверяются при каждой загрузке модели в память. Пересобираются скриптом `scripts/model-manifest.sh` после того, как новая версия модели проверена вручную.

## Инструменты сборки

| Инструмент | Зачем |
|---|---|
| Xcode 16 или новее | компилятор Swift и SDK |
| [XcodeGen](https://github.com/yonaskolb/XcodeGen) | генерация проекта Xcode из `project.yml` |

## Обновление зависимости

Изменение версии в `project.yml` и обновлённый `Package.resolved` входят в один коммит. После обновления проект собирается из чистого каталога сборки: закешированные артефакты пакета скрывают несовместимость с текущим компилятором, из-за чего однажды уже оказалось, что репозиторий не собирается на чистой машине. Разбор того случая лежит в [adr/0001-apple-silicon-only-and-fluidaudio-0-15.md](adr/0001-apple-silicon-only-and-fluidaudio-0-15.md).
