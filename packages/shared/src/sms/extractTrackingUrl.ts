const URL_RE = /https?:\/\/[^\s<>"{}|\\^`[\]]+/gi;
const DELIVERY_APP_HOSTS = ['doordash.com', 'dd.link', 'drd.sh'];

function isDeliveryAppUrl(raw: string): boolean {
  try {
    const host = new URL(raw).hostname.toLowerCase();
    return DELIVERY_APP_HOSTS.some((h) => host === h || host.endsWith(`.${h}`));
  } catch {
    return false;
  }
}

function extractFromSource(
  source: string
): { url: string; confidence: 'high' | 'medium' | 'low' } | null {
  const matches = source.match(URL_RE);
  if (!matches?.length) return null;
  const preferred = matches.find((u) => isDeliveryAppUrl(u));
  const url = preferred ?? matches[0];
  const confidence: 'high' | 'medium' | 'low' = preferred
    ? 'high'
    : matches.length > 1
      ? 'medium'
      : 'low';
  return { url: url.replace(/[),.]+$/g, ''), confidence };
}

export function extractTrackingUrl(text: string): {
  url?: string;
  confidence: 'high' | 'medium' | 'low';
} {
  // Texts sometimes break a link right after "https://" or a slash.
  const repaired = text.replace(/(https?:\/\/(?:\S*\/)?)\s+(?=\S)/gi, '$1');
  return extractFromSource(repaired) ?? { confidence: 'low' };
}
