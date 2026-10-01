# Voca

Диктовка для macOS: удерживаете `⌃⌥`, говорите, отпускаете, текст появляется в том окне, где стоял курсор. Распознавание идёт на самом компьютере, речь и расшифровки никуда не отправляются.

Модель распознавания выбирается в настройках: Parakeet TDT быстрее, Qwen3-ASR точнее на речи, где русский смешан с английским. Загружается только выбранная, удалить лишнюю можно там же.

Приложение видит нажатия клавиш и печатает в чужие окна, поэтому границы того, что оно делает с данными, описаны отдельно и проверяются командами: [карта данных](docs/security-data-map.md), [разрешения](docs/security-permissions.md), [модель угроз](docs/security-threat-model.md).

## Установка

Готовых сборок нет, приложение собирается из исходников на своей машине. Полный порядок с требованиями, подписью, разрешениями и удалением лежит в **[docs/install.md](docs/install.md)**. Коротко:

```bash
git clone git@github.com:semyonsurkov/voca.git
cd voca
./scripts/build-macos.sh
cp -R apps/macos/build/Build/Products/ReleaseOffline/Voca.app /Applications/
```

Нужен Mac на Apple Silicon с macOS 15 Sequoia и новее, Xcode из App Store с компонентом Metal Toolchain и `xcodegen`.

## Конфигурации сборки

| Конфигурация | Что внутри |
|---|---|
| `ReleaseOffline` | распознавание только локальной моделью, код внешних провайдеров не компилируется. Эта сборка отдаётся людям |
| `Release` | личная версия автора, дополнительно умеет распознавать через Groq и OpenAI |
| `Debug` | то же, что `Release`, без оптимизаций |

Скрипт сборки принимает конфигурацию аргументом:

```bash
./scripts/build-macos.sh Release
```

## Структура репозитория

```
apps/macos       нативный macOS-клиент на Swift 6 и SwiftUI
apps/desktop     клиент для Windows на Tauri и React
packages/shared  общие компоненты интерфейса для веб-части
supabase         локальная конфигурация Supabase для облачного режима Windows-клиента
scripts          сборка и обслуживание
docs             документация, начинать с docs/README.md
openspec         планирование изменений
```

macOS-клиент и Windows-клиент независимы: общего кода у них нет, и это описание относится к macOS-клиенту. Продуктовое описание Windows-версии лежит в [docs/desktop-windows.md](docs/desktop-windows.md).

## Разработка

```bash
# сборка личной конфигурации
./scripts/build-macos.sh Release

# журнал приложения
log stream --predicate 'subsystem == "com.semyonsurkov.voca"' --style compact

# пересобрать контрольные суммы модели после её обновления
./scripts/model-manifest.sh
```

Изменения планируются через OpenSpec: `openspec list` покажет активные, артефакты лежат в `openspec/changes/`.

## Лицензия

Код под MIT, см. [LICENSE](LICENSE). О найденных уязвимостях пишите по адресу из [SECURITY.md](SECURITY.md).

Модели распознавания лицензируются отдельно и загружаются на машину пользователя из HuggingFace и GitHub Releases. `Qwen3-ASR-0.6B` под Apache-2.0 от Alibaba Cloud. `parakeet-tdt-0.6b-v3` и `nemotron-3.5-asr-streaming-0.6b` созданы NVIDIA, первая под CC-BY-4.0, вторая под OpenMDW-1.1, обе требуют указания авторства. `GigaAM v3` от SberDevices под MIT. Все четыре допускают коммерческое использование. Подробности, включая лицензии конвертированных весов, в [docs/dependencies.md](docs/dependencies.md).
