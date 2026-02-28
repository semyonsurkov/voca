// Генерация мягких ненавязчивых звуков
// Похоже на тихий "pop" - короткий и приятный

const audioContext = new AudioContext();

export function playStartSound() {
  const ctx = audioContext;
  const now = ctx.currentTime;

  const oscillator = ctx.createOscillator();
  const gainNode = ctx.createGain();

  oscillator.connect(gainNode);
  gainNode.connect(ctx.destination);

  // Sine - мягкая волна
  oscillator.type = 'sine';

  // Быстрое повышение частоты - похоже на "поп"
  oscillator.frequency.setValueAtTime(400, now);
  oscillator.frequency.exponentialRampToValueAtTime(600, now + 0.04);

  // Короткий и чёткий
  gainNode.gain.setValueAtTime(0, now);
  gainNode.gain.linearRampToValueAtTime(0.08, now + 0.005);
  gainNode.gain.exponentialRampToValueAtTime(0.001, now + 0.05);

  oscillator.start(now);
  oscillator.stop(now + 0.05);
}

export function playStopSound() {
  const ctx = audioContext;
  const now = ctx.currentTime;

  const oscillator = ctx.createOscillator();
  const gainNode = ctx.createGain();

  oscillator.connect(gainNode);
  gainNode.connect(ctx.destination);

  oscillator.type = 'sine';

  // Быстрое понижение - мягкое завершение
  oscillator.frequency.setValueAtTime(500, now);
  oscillator.frequency.exponentialRampToValueAtTime(300, now + 0.05);

  // Тихий и мягкий
  gainNode.gain.setValueAtTime(0, now);
  gainNode.gain.linearRampToValueAtTime(0.06, now + 0.005);
  gainNode.gain.exponentialRampToValueAtTime(0.001, now + 0.06);

  oscillator.start(now);
  oscillator.stop(now + 0.06);
}
