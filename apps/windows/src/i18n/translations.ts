export const translations = {
  ru: {
    // Sidebar
    sidebar: {
      dictation: 'Диктовка',
      history: 'История',
      aiCommands: 'AI-команды',
      stats: 'Статистика',
      integrations: 'Интеграции',
      settings: 'Настройки',
      collapsePanel: 'Свернуть панель',
      expandPanel: 'Развернуть меню',
    },

    // Dictation Area
    dictation: {
      startRecording: 'Начать запись',
      stopRecording: 'Остановить запись',
      recordingInProgress: 'Идёт запись...',
      pressToRecord: 'Нажмите для записи',
      shortcutHint: 'Удерживайте',
      forRecording: 'для записи',
    },

    // Transcript Box
    transcript: {
      title: 'Последняя запись',
      placeholder: 'Ваш текст появится здесь...',
      copy: 'Копировать',
      copied: 'Скопировано!',
      clear: 'Очистить',
      aiProcessing: 'AI-обработка',
    },

    // Stats
    stats: {
      title: 'Статистика',
      subtitle: 'Ваши показатели использования',
      wordsToday: 'Слов сегодня',
      recordingTime: 'Время записи',
      totalWords: 'Всего слов',
      totalHours: 'Всего часов',
    },

    // History
    history: {
      title: 'История записей',
      subtitle: 'Все ваши голосовые записи в одном месте',
      search: 'Поиск...',
      filterAll: 'Все',
      filterToday: 'Сегодня',
      filterWeek: 'Неделя',
      filterMonth: 'Месяц',
      delete: 'Удалить',
      copy: 'Копировать',
    },

    // Settings
    settings: {
      title: 'Настройки',
      language: 'Язык',
      recognitionLanguage: 'Язык распознавания',
      recognitionLanguageDesc: 'Выберите язык для транскрипции',
      autoDetect: 'Автоопределение',
      theme: 'Тема',
      themeDark: 'Тёмная',
      themeLight: 'Светлая',
      themeSystem: 'Системная',
      dictation: 'Диктовка',
      aiCorrection: 'AI-коррекция',
      aiCorrectionDesc: 'Удалять слова-паразиты и улучшать текст',
      globalHotkey: 'Глобальная горячая клавиша',
      globalHotkeyDesc: 'Для записи в любом приложении',
      hotkeys: 'Горячие клавиши',
      startStopRecording: 'Начать/остановить запись',
      undoLast: 'Отменить последнюю транскрипцию',
      interfaceLanguage: 'Язык интерфейса',
      interfaceLanguageDesc: 'Язык приложения',
    },

    // Integrations
    integrations: {
      title: 'Интеграции',
      subtitle: 'Подключите внешние сервисы',
      comingSoon: 'Интеграции в разработке',
      comingSoonDesc: 'Здесь будут интеграции с Notion, Trello и другими сервисами',
    },

    // AI Commands
    aiCommands: {
      title: 'AI-команды',
      subtitle: 'Создавайте голосовые команды для AI',
      comingSoon: 'AI-команды в разработке',
      comingSoonDesc: 'Здесь будут ваши персональные голосовые команды',
    },

    // Common
    common: {
      inDevelopment: 'Раздел в разработке',
      inDevelopmentDesc: 'Раздел "{{section}}" пока в разработке. Выберите другой раздел в меню слева.',
    },
  },

  en: {
    // Sidebar
    sidebar: {
      dictation: 'Dictation',
      history: 'History',
      aiCommands: 'AI Commands',
      stats: 'Stats',
      integrations: 'Integrations',
      settings: 'Settings',
      collapsePanel: 'Collapse panel',
      expandPanel: 'Expand menu',
    },

    // Dictation Area
    dictation: {
      startRecording: 'Start recording',
      stopRecording: 'Stop recording',
      recordingInProgress: 'Recording...',
      pressToRecord: 'Press to record',
      shortcutHint: 'Hold',
      forRecording: 'to record',
    },

    // Transcript Box
    transcript: {
      title: 'Latest Recording',
      placeholder: 'Your text will appear here...',
      copy: 'Copy',
      copied: 'Copied!',
      clear: 'Clear',
      aiProcessing: 'AI Processing',
    },

    // Stats
    stats: {
      title: 'Statistics',
      subtitle: 'Your usage metrics',
      wordsToday: 'Words today',
      recordingTime: 'Recording time',
      totalWords: 'Total words',
      totalHours: 'Total hours',
    },

    // History
    history: {
      title: 'Recording History',
      subtitle: 'All your voice recordings in one place',
      search: 'Search...',
      filterAll: 'All',
      filterToday: 'Today',
      filterWeek: 'Week',
      filterMonth: 'Month',
      delete: 'Delete',
      copy: 'Copy',
    },

    // Settings
    settings: {
      title: 'Settings',
      language: 'Language',
      recognitionLanguage: 'Recognition language',
      recognitionLanguageDesc: 'Select language for transcription',
      autoDetect: 'Auto detect',
      theme: 'Theme',
      themeDark: 'Dark',
      themeLight: 'Light',
      themeSystem: 'System',
      dictation: 'Dictation',
      aiCorrection: 'AI correction',
      aiCorrectionDesc: 'Remove filler words and improve text',
      globalHotkey: 'Global hotkey',
      globalHotkeyDesc: 'For recording in any app',
      hotkeys: 'Hotkeys',
      startStopRecording: 'Start/stop recording',
      undoLast: 'Undo last transcription',
      interfaceLanguage: 'Interface language',
      interfaceLanguageDesc: 'App language',
    },

    // Integrations
    integrations: {
      title: 'Integrations',
      subtitle: 'Connect external services',
      comingSoon: 'Integrations coming soon',
      comingSoonDesc: 'Integrations with Notion, Trello and other services will be here',
    },

    // AI Commands
    aiCommands: {
      title: 'AI Commands',
      subtitle: 'Create voice commands for AI',
      comingSoon: 'AI Commands coming soon',
      comingSoonDesc: 'Your personal voice commands will be here',
    },

    // Common
    common: {
      inDevelopment: 'Section in development',
      inDevelopmentDesc: 'Section "{{section}}" is under development. Select another section from the menu on the left.',
    },
  },
};

export type Language = keyof typeof translations;
export type TranslationKey = keyof typeof translations.ru;
