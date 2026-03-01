export function formatAppName(appName: string | null, language: 'ru' | 'en'): string {
  if (!appName || appName === 'unknown') {
    return language === 'ru' ? 'Неизвестно' : 'Unknown';
  }

  let normalized = appName.trim();

  if (normalized.includes('\\')) {
    const parts = normalized.split('\\');
    normalized = parts[parts.length - 1] ?? normalized;
  }

  normalized = normalized.replace(/\.exe$/i, '').trim();

  if (!normalized) {
    return language === 'ru' ? 'Неизвестно' : 'Unknown';
  }

  if (normalized === normalized.toLowerCase()) {
    return normalized.charAt(0).toUpperCase() + normalized.slice(1);
  }

  return normalized;
}
