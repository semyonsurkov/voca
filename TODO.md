# Voca — что осталось сделать

## macOS (apps/macos)

### Auth (Фаза 4)
- [ ] Supabase OAuth — Google и GitHub через `voca://auth-callback`
- [ ] Email + password, magic-link
- [ ] `AuthModel.swift` — сессия, user, mode (account/local), автообновление токена
- [ ] `SupabaseClientProvider.swift` — инициализация клиента из `Secrets.xcconfig`
- [ ] Экран входа (в главном окне или отдельное окно)

### Облачный синк (Фаза 4)
- [ ] `CloudSync.swift` — insert в `transcript_requests` после каждой диктовки
- [ ] Чтение истории из `transcript_requests` (account mode) с мёрджем с local SwiftData
- [ ] Чтение `user_usage_stats` и `user_app_stats` для экрана Stats
- [ ] `LocalImport.swift` — импорт локальной SwiftData-истории в облако при первом входе
- [ ] Удаление записей: только локальное (нет DELETE-политики в RLS), либо добавить миграцию Supabase

### Stats (Фаза 3, частично)
- [ ] `StatsView` — реальные данные вместо заглушки
  - Карточки: слова сегодня, запросы сегодня, всего слов/символов, время записи
  - Топ-5 приложений (агрегат из SwiftData)
  - Account mode: читать из `user_usage_stats` / `user_app_stats`
  - «Последняя синхронизация» метка

### Settings (Фаза 3, частично)
- [ ] **Language** — переключатель языка интерфейса (ru/en) + языка распознавания
- [ ] **Theme** — dark/light переключатель (сейчас всегда dark)
- [ ] **Hotkey** — UI захвата пользовательской комбинации (сейчас только JSON в UserDefaults)
- [ ] **App** — «Запуск при входе» (`SMAppService`); «Показывать в Dock» (`setActivationPolicy`)
- [ ] **DictationMode** — переключатель Online/Offline; выбор модели Groq; rate-limit карточка; ключи OpenAI/OpenRouter
- [ ] **Offline (заглушка)** — показать «недоступно» (Whisper не в объёме)

### UI / доводка
- [ ] Анимированный переход от флоу-бара в idle после окончания диктовки (сейчас мгновенно)
- [ ] Уведомление об ошибке (TranscriptionError) во флоу-баре (сейчас только `.error` состояние)
- [ ] Экран онбординга: после выдачи всех разрешений и нажатия «Продолжить» — показать подсказку по хоткею
- [ ] Иконка в меню-баре: анимация при записи (пульсация / заливка)
- [ ] Поддержка светлой темы (сейчас токены захардкожены под dark)

### Инфраструктура
- [ ] Подпись (Developer ID) + нотаризация для раздачи
- [ ] Настроить `hardened runtime` + entitlement-исключения под CGEvent и Keychain
- [ ] CI/CD: автосборка `.dmg` при тэге

---

## Desktop / Windows (apps/desktop)

### Баги macOS-сборки Tauri
> Tauri-клиент (`apps/desktop`) — основной для Windows, но запускается и на macOS с визуальными проблемами:
- [ ] traffic-light кнопки перекрывают сайдбар (`MainLayout.tsx:138`, `height: 100vh` без верхнего инсета)
- [ ] Шрифт DM Sans не загружается → падает в San Francisco
- [ ] Часть `--space-*` токенов не определена в `global.css`

### Функции (паритет с macOS-клиентом)
- [ ] История: кнопка «Удалить» — добавить DELETE RLS-политику в Supabase (`supabase/migrations/`)
- [ ] Offline-режим (Whisper) — реализован на стороне Rust (`whisper.rs`), но UI-переключатель не проброшен в Settings

---

## Backend / Supabase

- [ ] DELETE RLS-политика для `transcript_requests` (нужна и macOS, и Windows клиентам)
- [ ] Проверить, что `user_usage_stats` и `user_app_stats` заполняются триггерами при insert из macOS-клиента
- [ ] Тестовый Supabase-проект для CI (чтобы не гонять на production при каждом PR)

---

## Общее

- [ ] `README.md` — секция macOS: требования (Xcode 16, XcodeGen), сборка, `Secrets.xcconfig`
- [ ] Monorepo CI: отдельные пайплайны для `apps/macos` и `apps/desktop`
