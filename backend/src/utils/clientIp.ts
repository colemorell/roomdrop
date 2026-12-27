import type { CallableRequest } from 'firebase-functions/v2/https';

export function clientIp(request: CallableRequest<unknown>): string {
  const header = request.rawRequest?.headers?.['x-forwarded-for'];
  const forwarded = Array.isArray(header) ? header.join(',') : header;
  // The proxy appends the real address last; earlier entries can be set by the caller.
  const last = forwarded?.split(',').pop()?.trim();
  return last || request.rawRequest?.ip || 'unknown';
}
