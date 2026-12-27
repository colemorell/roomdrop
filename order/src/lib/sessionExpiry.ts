const KEY = 'rd_session_expires';
const THIRTY_DAYS_MS = 30 * 24 * 60 * 60 * 1000;

export function markSessionStart(): void {
  try {
    localStorage.setItem(KEY, String(Date.now() + THIRTY_DAYS_MS));
  } catch {}
}

export function isSessionExpired(): boolean {
  try {
    const raw = localStorage.getItem(KEY);
    if (!raw) return false;
    return Date.now() > Number(raw);
  } catch {
    return false;
  }
}

export function clearSession(): void {
  try {
    localStorage.removeItem(KEY);
  } catch {}
}
