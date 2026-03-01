// Генерация мягких ненавязчивых звуков
// Похоже на тихий "pop" - короткий и приятный

let audioContext: AudioContext | null = null;
let isInitialized = false;

// Гарантируем, что AudioContext активирован
async function getAudioContext(): Promise<AudioContext> {
  if (!audioContext) {
    audioContext = new AudioContext();
  }

  // Активируем контекст, если он в suspended состоянии
  if (audioContext.state === 'suspended') {
    await audioContext.resume();
  }

  return audioContext;
}

async function playSound(frequencyStart: number, frequencyEnd: number, maxGain: number, duration: number) {
  try {
    const ctx = await getAudioContext();
    playSoundWithReadyContext(ctx, frequencyStart, frequencyEnd, maxGain, duration);
  } catch (e) {
    // Игнорируем ошибки аудио (например, если пользователь не взаимодействовал со страницей)
    console.debug('Audio play error:', e);
  }
}

function playSoundWithReadyContext(
  ctx: AudioContext,
  frequencyStart: number,
  frequencyEnd: number,
  maxGain: number,
  duration: number
) {
  const now = ctx.currentTime;
  const oscillator = ctx.createOscillator();
  const gainNode = ctx.createGain();

  oscillator.connect(gainNode);
  gainNode.connect(ctx.destination);

  oscillator.type = 'sine';
  oscillator.frequency.setValueAtTime(frequencyStart, now);
  oscillator.frequency.exponentialRampToValueAtTime(frequencyEnd, now + 0.04);

  // Плавная атака и затухание - eliminates clicks/pops
  gainNode.gain.setValueAtTime(0, now);
  gainNode.gain.linearRampToValueAtTime(maxGain, now + 0.01);
  gainNode.gain.exponentialRampToValueAtTime(0.001, now + duration);

  oscillator.start(now);
  oscillator.stop(now + duration);
}

export async function playStartSound() {
  await playSound(400, 600, 0.15, 0.05);
}

export async function playStopSound() {
  await playSound(500, 300, 0.12, 0.06);
}

// Предварительная инициализация AudioContext
export async function initAudioContext() {
  if (isInitialized) return;

  await getAudioContext();
  isInitialized = true;
}
