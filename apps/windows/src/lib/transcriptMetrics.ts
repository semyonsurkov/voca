export function countWords(text: string): number {
  const normalized = text.trim();
  if (!normalized) {
    return 0;
  }

  return normalized.split(/\s+/).filter(Boolean).length;
}

export function countCharacters(text: string): number {
  return text.length;
}

export function getTranscriptMetrics(text: string) {
  return {
    wordCount: countWords(text),
    characterCount: countCharacters(text),
  };
}
