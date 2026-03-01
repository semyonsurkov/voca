# Voca

`Voca` — desktop-приложение на `Tauri + React` для диктовки, локального хранения истории, оффлайн/онлайн распознавания и облачной синхронизации.

## Структура

- `apps/windows` — основное Windows-приложение
- `apps/windows/src-tauri` — Rust/Tauri backend
- `packages` — shared-пакеты
- `supabase` — локальная конфигурация Supabase для auth/sync
- `doc` — продуктовая и аналитическая документация

## Требования

- `Node.js` 20+
- `pnpm` 10+
- `Rust` stable
- Tauri prerequisites для Windows
- Docker Desktop, если нужен локальный Supabase

## Быстрый старт

```bash
pnpm install
pnpm --filter @voca/windows tauri dev
```

## Основные команды

Из корня репозитория:

```bash
npm run dev
npm run build
npm run tauri -- dev
npm run supabase:start
npm run supabase:stop
npm run supabase:reset
```

Только для desktop-клиента:

```bash
pnpm --filter @voca/windows dev
pnpm --filter @voca/windows build
pnpm --filter @voca/windows tauri dev
```

## Окружение и секреты

- Клиентские переменные для SPA лежат в `apps/windows/.env`
- OAuth secrets и server-only значения должны жить вне фронтенда
- Для локального auth-flow используется self-hosted Supabase из папки `supabase`

## Режимы работы

### Локальный режим

- доступен без регистрации
- история и статистика хранятся локально
- локальная база и файловое хранилище используются как источник данных

### Облачный режим

- включается после входа через Supabase Auth
- история и статистика синхронизируются через сервер
- локальные данные остаются доступными для desktop-режима

## Как устроено приложение

### Запись и диктовка

- старт/стоп записи идут через глобальную горячую клавишу или UI
- звук start/stop воспроизводится нативно через Tauri
- при включённой настройке `Mute music while dictating` приложение временно снижает общую системную громкость во время записи

### Flow bar

- overlay-окно создаётся отдельным `recording` webview
- позиция сохраняется между перезапусками
- режим отображения управляется настройкой `Show Flow bar at all times`

### История

- каждая запись получает текст, длительность, счётчики слов/символов и привязку к активному приложению
- история доступна в UI и синхронизируется с файловой системой, если пользователь вручную удалил папки записей

### Auth

- основной auth flow идёт через Supabase
- поддерживаются локальный режим без аккаунта и облачный режим с аккаунтом
- OAuth для desktop идёт через внешний браузер и возврат обратно в приложение

## Troubleshooting

### `tauri dev` не стартует

- убедись, что не висит старый `tauri-app.exe`
- если бинарь залочен, закрой старое окно приложения и запусти команду снова

### Vite слушает не тот хост

- dev server должен быть доступен по `http://127.0.0.1:1420`
- если Tauri ждёт фронтенд, но не находит его, проверь `vite.config.ts` и `tauri.conf.json`

### Не работает локальный Supabase

- запусти `npm run supabase:start`
- проверь `supabase/config.toml`
- убедись, что Docker запущен

### Не срабатывает OAuth

- проверь redirect URI в провайдере
- проверь, что локальный Supabase поднят
- проверь, что deep-link `voca://` разрешён и Tauri запущен именно через `pnpm tauri dev`

## Проверка перед коммитом

```bash
pnpm --filter @voca/windows build
cd apps/windows/src-tauri
cargo check
```
