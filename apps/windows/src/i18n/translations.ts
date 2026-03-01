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
      autoSend: 'Автоотправка',
      autoSendDesc: 'Нажимать Enter после вставки текста',
      onlineMode: 'Онлайн',
      onlineModeDesc: 'Через OpenAI API, быстро и точно',
      offlineMode: 'Оффлайн',
      offlineModeDesc: 'Без интернета, локальная модель',
    },

    // Recognition Box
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
      recognitionLanguageDesc: 'Выберите язык для распознавания',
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
      undoLast: 'Отменить последнее распознавание',
      interfaceLanguage: 'Язык интерфейса',
      interfaceLanguageDesc: 'Язык приложения',
      offlineMode: 'Офлайн-режим',
      offlineModeDesc: 'Использовать локальную модель Whisper',
      model: 'Модель',
      modelDesc: 'Выберите модель распознавания',
      fastMode: 'Режим скорости',
      fastModeFast: 'Быстро',
      fastModeFastDesc: 'Максимальная скорость для коротких команд',
      fastModeAccurate: 'Точно',
      fastModeAccurateDesc: 'Высокая точность для длинных текстов',
      // Models
      modelTiny: 'Tiny',
      modelTinyDesc: '39 МБ • Максимальная скорость • Базовая точность',
      modelBase: 'Base',
      modelBaseDesc: '74 МБ • Быстрая • Хорошая точность',
      modelSmall: 'Small',
      modelSmallDesc: '244 МБ • Средняя скорость • Отличная точность',
      modelMedium: 'Medium',
      modelMediumDesc: '769 МБ • Медленная • Лучшая точность',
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
      autoSend: 'Auto send',
      autoSendDesc: 'Press Enter after pasting text',
      onlineMode: 'Online',
      onlineModeDesc: 'Via OpenAI API, fast and accurate',
      offlineMode: 'Offline',
      offlineModeDesc: 'No internet, local model',
    },

    // Recognition Box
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
      recognitionLanguageDesc: 'Select language for recognition',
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
      undoLast: 'Undo last recognition',
      interfaceLanguage: 'Interface language',
      interfaceLanguageDesc: 'App language',
      offlineMode: 'Offline mode',
      offlineModeDesc: 'Use local Whisper model',
      model: 'Model',
      modelDesc: 'Select recognition model',
      fastMode: 'Speed mode',
      fastModeFast: 'Fast',
      fastModeFastDesc: 'Maximum speed for short commands',
      fastModeAccurate: 'Accurate',
      fastModeAccurateDesc: 'High accuracy for long texts',
      // Models
      modelTiny: 'Tiny',
      modelTinyDesc: '39 MB • Fastest • Basic accuracy',
      modelBase: 'Base',
      modelBaseDesc: '74 MB • Fast • Good accuracy',
      modelSmall: 'Small',
      modelSmallDesc: '244 MB • Medium speed • Excellent accuracy',
      modelMedium: 'Medium',
      modelMediumDesc: '769 MB • Slow • Best accuracy',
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
