const ETA_PATTERNS: RegExp[] = [
  /(?:will )?arrive between\s+([^.\n]+)/i,
  /arriving\s+(?:by|around|at)\s+([^.\n]+)/i,
  /estimated\s+(?:arrival|delivery)[^\n:]*:?\s*([^\n.]+)/i,
  /ETA[:\s]+([^\n.]+)/i,
  /(?:deliver(?:y|ed))\s+(?:by|before|around)\s+([^\n.]+)/i,
  /\b(\d{1,2}:\d{2}\s*(?:AM|PM)?)\b/i,
  /\b(\d{1,2}\/\d{1,2}(?:\/\d{2,4})?\s+\d{1,2}:\d{2}\s*(?:AM|PM)?)\b/i,
];

export function extractEta(text: string): {
  etaText?: string;
  confidence: 'high' | 'medium' | 'low';
} {
  for (const re of ETA_PATTERNS) {
    const m = re.exec(text);
    if (m?.[1]) {
      const etaText = m[1].trim().slice(0, 120);
      return {
        etaText,
        confidence: /arriving|arrive between|estimated|ETA/i.test(m[0]) ? 'high' : 'medium',
      };
    }
  }
  return { confidence: 'low' };
}
