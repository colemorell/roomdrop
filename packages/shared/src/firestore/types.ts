import type { OrderStatus } from '../order/status';

export type FirestoreTimestamp = { toMillis(): number; seconds?: number; nanoseconds?: number };

export type UserRole = 'user' | 'courier' | 'admin';

export type AccountState = 'active' | 'disabled';

export type DropDeliveryPreference = 'leave_at_door' | 'hand_to_me';

export interface UserDoc {
  uid: string;
  phoneE164: string;
  displayName?: string;
  dormBuilding?: string;
  room?: string;
  campusId?: string;
  fcmTokens?: string[];
  notifyAvailableOrders?: boolean;
  role: UserRole;
  runnerBanned?: boolean;
  runnerBannedAt?: FirestoreTimestamp;
  dev?: boolean;
  accountState: AccountState;
  dropDeliveryPreference?: DropDeliveryPreference;
  welcomeFreeDropClaimed?: boolean;
  createdAt: FirestoreTimestamp;
  updatedAt: FirestoreTimestamp;
}

export type OrderSessionStatus = 'active' | 'expired' | 'completed';

export interface OrderSessionDoc {
  userId: string;
  orderId?: string;
  twilioNumberE164: string;
  reservedUntil: FirestoreTimestamp;
  status: OrderSessionStatus;
  createdAt: FirestoreTimestamp;
  updatedAt?: FirestoreTimestamp;
}

export interface OrderDoc {
  orderId?: string;
  sessionId: string;
  userId: string;
  status: OrderStatus;
  dropBuildingLabel?: string;
  campusId?: string;
  dropBuildingId?: string;
  dropDeliveryPreference?: DropDeliveryPreference;
  merchantName?: string;
  trackingUrl?: string;
  etaText?: string;
  etaTimestamp?: FirestoreTimestamp;
  customerNameHint?: string;
  assignedCourierId?: string;
  assignedCourierDisplayName?: string;
  assignmentId?: string;
  parserConfidence?: number;
  lastRawMessageId?: string;
  orderTextLinkedAt?: FirestoreTimestamp;
  deliveryPhotoUrl?: string;
  stripePaymentIntentId?: string | null;
  stripePaymentStatus?: string;
  paymentAmountCents?: number;
  paymentCurrency?: string;
  paymentComped?: boolean;
  stripeChargeId?: string | null;
  stripeRunnerTransferId?: string;
  runnerShareCents?: number;
  platformShareCents?: number;
  runnerTransferStatus?: 'none' | 'pending_connect' | 'pending' | 'posted' | 'failed' | 'reversed';
  runnerTransferCreatedAt?: FirestoreTimestamp;
  rushBonusCents?: number;
  runnerPayoutTier?: 'standard' | 'rush';
  runnerCanceledAt?: FirestoreTimestamp;
  runnerCancelReason?: string;
  loyaltyComped?: boolean;
  welcomeOfferComped?: boolean;
  loyaltyFreeOrderRefunded?: boolean;
  customerIsVip?: boolean;
  committedCourierId?: string;
  committedCourierDocId?: string;
  committedAt?: FirestoreTimestamp;
  tipAmountCents?: number;
  tipWindowOpenAt?: FirestoreTimestamp;
  tipWindowExpiresAt?: FirestoreTimestamp;
  tipWindowStatus?: 'open' | 'closed';
  createdAt: FirestoreTimestamp;
  updatedAt: FirestoreTimestamp;
}

export type OrderEventType =
  | 'session_created'
  | 'sms_received'
  | 'status_changed'
  | 'courier_assigned'
  | 'manual_update'
  | 'session_expired'
  | 'number_released';

export interface OrderEventDoc {
  orderId: string;
  type: OrderEventType;
  message?: string;
  metadata?: Record<string, unknown>;
  actorUid?: string;
  createdAt: FirestoreTimestamp;
}

export interface RawMessageDoc {
  twilioSid?: string;
  from: string;
  to: string;
  body: string;
  receivedAt: FirestoreTimestamp;
  userId?: string;
  orderSessionId?: string;
  orderId?: string;
  parseResultSnapshot?: Record<string, unknown>;
}

export type TwilioNumberState = 'available' | 'reserved' | 'inactive';

export interface TwilioNumberDoc {
  e164: string;
  state: TwilioNumberState;
  sessionId?: string;
  reservedUntil?: FirestoreTimestamp;
  lastAssignedAt?: FirestoreTimestamp;
  updatedAt: FirestoreTimestamp;
}

export type RunnerConnectOnboardingStatus = 'not_started' | 'pending' | 'restricted' | 'complete';

export interface CourierDoc {
  displayName: string;
  phoneE164: string;
  userId?: string;
  active: boolean;
  runnerBanned?: boolean;
  createdAt: FirestoreTimestamp;
  updatedAt?: FirestoreTimestamp;
  stripeConnectAccountId?: string;
  connectOnboardingStatus?: RunnerConnectOnboardingStatus;
  stripeChargesEnabled?: boolean;
  stripePayoutsEnabled?: boolean;
  stripeRequirementsPastDue?: boolean;
  stripeDetailsSubmitted?: boolean;
  stripeConnectLastSyncedAt?: FirestoreTimestamp;
  runnerLifetimeEarningsCents?: number;
  runnerAccruedFromDeliveriesCents?: number;
  runnerPendingReleaseCents?: number;
  runnerWithdrawableCents?: number;
  campusId?: string;
  heldKeyBuildingIds?: string[];
}

export interface CourierStripePayoutEventDoc {
  amountCents: number;
  currency: string;
  status: string;
  arrivalDate: number | null;
  createdAt: FirestoreTimestamp;
}

export interface CourierPayoutQueueDoc {
  type?: 'tip';
  orderId?: string;
  customerUserId: string;
  runnerShareCents: number;
  platformShareCents: number;
  createdAt: FirestoreTimestamp;
}

export type AssignmentState = 'active' | 'completed' | 'canceled';

export interface AssignmentDoc {
  orderId: string;
  courierId: string;
  state: AssignmentState;
  createdByUid: string;
  createdAt: FirestoreTimestamp;
  completedAt?: FirestoreTimestamp;
}

export interface AdminSettingsFeatures {
  connectPayoutsEnabled?: boolean;
  requireRunnerPayoutSetupToAcceptOrders?: boolean;
  newDropRequestsPaused?: boolean;
  welcomeOfferEnabled?: boolean;
}

export interface AdminSettingsDoc {
  sessionDurationMs: number;
  orderSessionReservationMs?: number;
  dashboardShowRawSms?: boolean;
  features?: AdminSettingsFeatures;
  runnerShareBps?: number;
  runnerPayoutStandardCents?: number;
  updatedAt?: FirestoreTimestamp;
}

export interface CampusDoc {
  name: string;
  slug?: string;
  isLive: boolean;
  sortIndex: number;
  defaultCenter?: { lat: number; lng: number };
  mapSpan?: { latDelta: number; lngDelta: number };
  createdAt: FirestoreTimestamp;
  updatedAt?: FirestoreTimestamp;
}

export interface BuildingDoc {
  title: string;
  sortIndex: number;
  isActive: boolean;
  map: { lat: number; lng: number };
  streetLine?: string | null;
  legacyKey?: string;
  createdAt?: FirestoreTimestamp;
  updatedAt?: FirestoreTimestamp;
}

export interface GraphLayoutDoc {
  positions: Record<string, { x: number; y: number }>;
  updatedAt?: FirestoreTimestamp;
}

export interface GraphLabelDoc {
  text: string;
  x: number;
  y: number;
  createdAt: FirestoreTimestamp;
  updatedAt?: FirestoreTimestamp;
}

export interface AccessEdgeDoc {
  fromBuildingId: string;
  toBuildingId: string;
  createdAt?: FirestoreTimestamp;
}

export const LOYALTY_POINTS_PER_ORDER = 10;
export const LOYALTY_VIP_THRESHOLD = 50;
export const LOYALTY_FREE_ORDER_THRESHOLD = 100;
export const LOYALTY_VIP_DURATION_MS = 183 * 24 * 60 * 60 * 1000;

export interface LoyaltyData {
  points: number;
  lifetimePoints: number;
  vipStatus: boolean;
  vipGrantedAt: FirestoreTimestamp | null;
  vipExpiresAt: FirestoreTimestamp | null;
  freeOrdersAvailable: number;
  updatedAt: FirestoreTimestamp;
}

export type LoyaltyTransactionType =
  'earned' | 'redeemed' | 'vip_granted' | 'vip_expired' | 'adjusted';

export interface LoyaltyTransactionDoc {
  type: LoyaltyTransactionType;
  pointsDelta: number;
  balanceAfter: number;
  reason: string;
  metadata?: {
    orderId?: string;
    adminUid?: string;
    note?: string;
  };
  createdAt: FirestoreTimestamp;
}

export interface LoyaltyAccrualDoc {
  pointsAwarded: number;
  createdAt: FirestoreTimestamp;
}

export interface RequestedCampusDoc {
  title: string;
  createdAt: FirestoreTimestamp;
  updatedAt: FirestoreTimestamp;
}

export interface RequestedCampusInterestedUserDoc {
  uid: string;
  createdAt: FirestoreTimestamp;
}

export interface PublicCampusInterestSubmissionDoc {
  collegeTitle: string;
  email: string;
  source: 'web';
  recaptchaScore: number | null;
  placeId: string | null;
  createdAt: FirestoreTimestamp;
}

export interface WhatsNewArticleSection {
  heading: string;
  body: string;
}

export interface AroundCampusArticleSection {
  heading: string;
  body: string;
}

export interface EngagementAudienceDoc {
  entireApp: boolean;
  campuses: Array<{ campusId: string; buildingIds?: string[] }>;
}

export interface WhatsNewDoc {
  title: string;
  cardBody: string;
  imageUrl: string;
  articleSections: WhatsNewArticleSection[];
  ctaLabel?: string;
  ctaUrl?: string;
  sortIndex: number;
  published: boolean;
  engagementAudience?: EngagementAudienceDoc;
  scheduledEngagementCampaignId?: string;
  createdAt: FirestoreTimestamp;
  updatedAt: FirestoreTimestamp;
}

export interface AroundCampusDoc {
  title: string;
  cardBody: string;
  imageUrl: string;
  articleSections: AroundCampusArticleSection[];
  placeName: string;
  sortIndex: number;
  published: boolean;
  createdAt: FirestoreTimestamp;
  updatedAt: FirestoreTimestamp;
}

export interface EngagementCampaignDoc {
  pushTitle: string;
  pushBody: string;
  scheduledAt: FirestoreTimestamp;
  status: 'scheduled' | 'processing' | 'sent' | 'failed' | 'cancelled';
  audience: EngagementAudienceDoc;
  whatsNewId?: string | null;
  recipientCountEstimate?: number;
  pushAttempted?: number;
  pushFailures?: number;
  sentAt?: FirestoreTimestamp;
  errorMessage?: string;
  createdAt: FirestoreTimestamp;
  updatedAt: FirestoreTimestamp;
  createdByUid?: string;
}
