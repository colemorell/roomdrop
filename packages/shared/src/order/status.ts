export const ORDER_STATUSES = [
  'number_assigned',
  'awaiting_order_text',
  'order_detected',
  'eta_received',
  'eta_updated',
  'courier_assigned',
  'courier_heading_to_pickup',
  'picked_up',
  'delivering',
  'delivered',
  'delayed',
  'canceled',
  'issue',
] as const;

export type OrderStatus = (typeof ORDER_STATUSES)[number];

export const TERMINAL_ORDER_STATUSES: ReadonlySet<OrderStatus> = new Set(['delivered', 'canceled']);

export function isTerminalStatus(status: OrderStatus): boolean {
  return TERMINAL_ORDER_STATUSES.has(status);
}

const ALLOWED: Readonly<Record<OrderStatus, ReadonlySet<OrderStatus>>> = {
  number_assigned: new Set(['awaiting_order_text', 'canceled', 'issue']),
  awaiting_order_text: new Set(['order_detected', 'delayed', 'canceled', 'issue']),
  order_detected: new Set([
    'eta_received',
    'eta_updated',
    'delayed',
    'courier_assigned',
    'canceled',
    'issue',
  ]),
  eta_received: new Set(['eta_updated', 'delayed', 'courier_assigned', 'canceled', 'issue']),
  eta_updated: new Set(['eta_updated', 'delayed', 'courier_assigned', 'canceled', 'issue']),
  courier_assigned: new Set([
    'courier_heading_to_pickup',
    'picked_up',
    'delivering',
    'delayed',
    'canceled',
    'issue',
  ]),
  courier_heading_to_pickup: new Set(['picked_up', 'delivering', 'delayed', 'canceled', 'issue']),
  picked_up: new Set(['delivering', 'delayed', 'canceled', 'issue']),
  delivering: new Set(['delivered', 'delayed', 'canceled', 'issue']),
  delivered: new Set([]),
  delayed: new Set([
    'eta_received',
    'eta_updated',
    'order_detected',
    'courier_assigned',
    'canceled',
    'issue',
  ]),
  canceled: new Set([]),
  issue: new Set(['canceled', 'delivering', 'courier_assigned', 'order_detected']),
};

export type TransitionContext = {
  forceManual?: boolean;
};

export function canTransition(
  from: OrderStatus,
  to: OrderStatus,
  ctx?: TransitionContext
): boolean {
  if (from === to) return true;
  if (isTerminalStatus(from) && !ctx?.forceManual) return false;
  const set = ALLOWED[from];
  if (!set) return false;
  if (set.has(to)) return true;
  if (ctx?.forceManual) {
    return MANUAL_ANY_FROM_NON_TERMINAL.has(to) && !isTerminalStatus(from);
  }
  return false;
}

const MANUAL_ANY_FROM_NON_TERMINAL = new Set<OrderStatus>([
  'canceled',
  'issue',
  'delivered',
  'courier_assigned',
  'courier_heading_to_pickup',
  'picked_up',
  'delivering',
  'delayed',
  'eta_updated',
  'eta_received',
  'order_detected',
]);

export function applyOrderTransition(
  current: OrderStatus,
  next: OrderStatus,
  ctx?: TransitionContext
): OrderStatus {
  if (current === next) return current;
  if (!canTransition(current, next, ctx)) {
    throw new Error(`Invalid order transition: ${current} -> ${next}`);
  }
  return next;
}
