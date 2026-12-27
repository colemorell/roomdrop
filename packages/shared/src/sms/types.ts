import type { OrderStatus } from '../order/status';

export type SmsMessageType = 'first_confirmation' | 'update' | 'unknown';

export type SmsStatusFlags = {
  delivered?: boolean;
  canceled?: boolean;
  delayed?: boolean;
  pickedUp?: boolean;
  headingToPickup?: boolean;
  outForDelivery?: boolean;
};

export type FieldConfidence = 'high' | 'medium' | 'low';

export type ParseResult = {
  trackingUrl?: string;
  trackingUrlConfidence?: FieldConfidence;
  customerName?: string;
  customerNameConfidence?: FieldConfidence;
  etaText?: string;
  etaConfidence?: FieldConfidence;
  merchantName?: string;
  merchantNameConfidence?: FieldConfidence;
  messageType: SmsMessageType;
  flags: SmsStatusFlags;
  overallConfidence: number;
  suggestedStatusTransition?: OrderStatus;
};
