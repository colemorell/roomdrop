import type { SmsStatusFlags } from './types';

export function detectStatusFlags(text: string): SmsStatusFlags {
  const t = text.toLowerCase();
  const flags: SmsStatusFlags = {};

  if (/(?<!\bbe\s)\bdelivered\b|delivery\s+complete|left\s+at\s+the\s+door|handed\s+to/i.test(t)) {
    flags.delivered = true;
  }
  if (/\bcanceled\b|cancelled/i.test(t)) {
    flags.canceled = true;
  }
  if (/\bdelayed\b|running\s+late|later\s+than|updated\s+eta/i.test(t)) {
    flags.delayed = true;
  }
  if (/\bpicked\s+up\b|picked\s+your\s+order|order\s+picked/i.test(t)) {
    flags.pickedUp = true;
  }
  if (/heading\s+to|on\s+my\s+way\s+to\s+the\s+restaurant|going\s+to\s+pick/i.test(t)) {
    flags.headingToPickup = true;
  }
  if (/out\s+for\s+delivery|on\s+the\s+way\s+to\s+you|arriving\s+soon/i.test(t)) {
    flags.outForDelivery = true;
  }

  return flags;
}
