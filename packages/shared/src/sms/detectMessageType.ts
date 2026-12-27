import { extractTrackingUrl } from './extractTrackingUrl';

export type MessageType = 'first_confirmation' | 'update' | 'unknown';

const CONFIRM_KEYWORDS =
  /order\s+confirmed|thanks\s+for\s+your\s+order|your\s+order\s+has\s+been\s+placed|we\s+received\s+your\s+order/i;

export function detectMessageType(text: string): MessageType {
  const { url } = extractTrackingUrl(text);
  if (CONFIRM_KEYWORDS.test(text)) {
    return 'first_confirmation';
  }
  if (
    /update|changed|delayed|on\s+the\s+way|arriving|driver|picked\s+up|out\s+for\s+delivery|delivered|canceled|cancelled/i.test(
      text
    )
  ) {
    return 'update';
  }
  if (url) {
    return 'first_confirmation';
  }
  return 'unknown';
}
