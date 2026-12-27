import { clsx, type ClassValue } from 'clsx';
import { twMerge } from 'tailwind-merge';

export function cn(...inputs: ClassValue[]) {
  return twMerge(clsx(inputs));
}

export function formatE164Display(e164: string): string {
  const digits = e164.replace(/\D/g, '');
  if (digits.length === 11 && digits.startsWith('1')) {
    const n = digits.slice(1);
    return `+1 (${n.slice(0, 3)}) ${n.slice(3, 6)}-${n.slice(6)}`;
  }
  return e164;
}

export function orderStatusLabel(status: string): string {
  switch (status) {
    case 'number_assigned':
    case 'awaiting_order_text':
      return 'Waiting for your order';
    case 'order_detected':
      return 'Order confirmed';
    case 'eta_received':
    case 'eta_updated':
      return 'Order on its way';
    case 'courier_assigned':
      return 'Runner assigned';
    case 'courier_heading_to_pickup':
      return 'Runner heading to pick up';
    case 'picked_up':
      return 'Order picked up';
    case 'delivering':
      return 'Runner on the way';
    case 'delivered':
      return 'Delivered';
    case 'delayed':
      return 'Slight delay';
    case 'canceled':
      return 'Canceled';
    case 'issue':
      return 'Issue with order';
    default:
      return 'Order placed';
  }
}
