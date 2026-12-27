export function extractCustomerName(text: string): {
  name?: string;
  confidence: 'high' | 'medium' | 'low';
} {
  if (/\bsent you a gift on\b/i.test(text)) {
    return { confidence: 'low' };
  }
  const hi = /^(?:hi|hey)\s+([A-Z][a-z]+(?:\s+[A-Z][a-z]+)?)\b/m.exec(text);
  if (hi) {
    return { name: hi[1].trim(), confidence: 'medium' };
  }
  const orderFor = /order\s+for\s+([A-Z][a-z]+(?:\s+[A-Z][a-z]+)?)/i.exec(text);
  if (orderFor) {
    return { name: orderFor[1].trim(), confidence: 'medium' };
  }
  const dear = /(?:dear)\s+([A-Z][a-z]+)/i.exec(text);
  if (dear) {
    return { name: dear[1].trim(), confidence: 'low' };
  }
  return { confidence: 'low' };
}
