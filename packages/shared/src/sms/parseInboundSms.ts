import type { OrderStatus } from '../order/status';
import { detectMessageType } from './detectMessageType';
import { detectStatusFlags } from './detectStatusFlags';
import { extractCustomerName } from './extractCustomerName';
import { extractEta } from './extractEta';
import { extractTrackingUrl } from './extractTrackingUrl';
import type { ParseResult } from './types';

const MERCHANT_SNIPPET = /from\s+([^.\n]+?)(?:\.|\n|$)|at\s+([A-Z][^.\n]{2,40})/i;

export function extractMerchantName(text: string): {
  name?: string;
  confidence: 'high' | 'medium' | 'low';
} {
  const m = MERCHANT_SNIPPET.exec(text);
  if (m) {
    const name = (m[1] ?? m[2])?.trim();
    if (name && name.length > 2) {
      return { name: name.slice(0, 80), confidence: 'low' };
    }
  }
  return { confidence: 'low' };
}

function suggestStatusFromParse(
  current: OrderStatus | undefined,
  pr: Omit<ParseResult, 'suggestedStatusTransition' | 'overallConfidence'>
): OrderStatus | undefined {
  const { flags, messageType } = pr;
  if (flags.canceled) return 'canceled';
  if (flags.delivered) return 'delivered';
  if (flags.delayed) return 'delayed';
  if (
    flags.pickedUp &&
    current &&
    ['courier_heading_to_pickup', 'courier_assigned'].includes(current)
  ) {
    return 'picked_up';
  }
  if (flags.outForDelivery && current === 'picked_up') return 'delivering';

  if (messageType === 'first_confirmation' || pr.trackingUrl) {
    if (current === 'awaiting_order_text' || current === 'number_assigned') return 'order_detected';
  }
  if (pr.etaText && (current === 'order_detected' || current === 'eta_received')) {
    return current === 'eta_received' ? 'eta_updated' : 'eta_received';
  }
  if (messageType === 'update' && pr.etaText) {
    return 'eta_updated';
  }
  return undefined;
}

export function parseInboundSms(body: string, currentOrderStatus?: OrderStatus): ParseResult {
  const tracking = extractTrackingUrl(body);
  const customer = extractCustomerName(body);
  const eta = extractEta(body);
  const merchant = extractMerchantName(body);
  const messageType = detectMessageType(body);
  const flags = detectStatusFlags(body);

  const scores = [
    tracking.confidence === 'high' ? 0.9 : tracking.confidence === 'medium' ? 0.6 : 0.2,
    customer.confidence === 'high' ? 0.85 : customer.confidence === 'medium' ? 0.5 : 0.2,
    eta.confidence === 'high' ? 0.85 : eta.confidence === 'medium' ? 0.55 : 0.2,
  ];
  const overallConfidence = scores.reduce((a, b) => a + b, 0) / scores.length;

  const base: Omit<ParseResult, 'suggestedStatusTransition' | 'overallConfidence'> = {
    trackingUrl: tracking.url,
    trackingUrlConfidence: tracking.confidence,
    customerName: customer.name,
    customerNameConfidence: customer.confidence,
    etaText: eta.etaText,
    etaConfidence: eta.confidence,
    merchantName: merchant.name,
    merchantNameConfidence: merchant.confidence,
    messageType,
    flags,
  };

  const suggestedStatusTransition = suggestStatusFromParse(currentOrderStatus, base);

  return {
    ...base,
    overallConfidence: Math.round(overallConfidence * 100) / 100,
    suggestedStatusTransition,
  };
}
