export function normalizeE164ToCanonical(input: string): string {
  if (input == null || typeof input !== 'string') {
    return '';
  }
  const digitsOnly = input.replace(/\D/g, '');
  if (digitsOnly.length === 0) {
    return input.trim();
  }
  if (digitsOnly.length === 10) {
    return `+1${digitsOnly}`;
  }
  if (digitsOnly.length === 11 && digitsOnly.startsWith('1')) {
    return `+${digitsOnly}`;
  }
  return `+${digitsOnly}`;
}

function isNanpDigitRun(digits: string): boolean {
  return digits.length <= 10 || (digits.length === 11 && digits.startsWith('1'));
}

function extractNanpNationalDigits(digits: string): string {
  if (!digits) return '';
  if (digits.length === 1 && digits === '1') return '';
  if (digits.startsWith('1') && digits.length > 1) {
    return digits.slice(1, 11);
  }
  return digits.slice(0, 10);
}

function formatNanpFromNational(national: string): string {
  const n = national.slice(0, 10);
  const a = n.slice(0, 3);
  const b = n.slice(3, 6);
  const c = n.slice(6, 10);
  if (n.length === 0) return '+1';
  if (n.length <= 3) return `+1 (${a}`;
  if (n.length <= 6) return `+1 (${a}) ${b}`;
  return `+1 (${a}) ${b}-${c}`;
}

export function formatPhoneInputDisplay(raw: string): string {
  const d = raw.replace(/\D/g, '');
  if (!d) return '';
  if (isNanpDigitRun(d)) {
    return formatNanpFromNational(extractNanpNationalDigits(d));
  }
  return `+${d}`;
}
