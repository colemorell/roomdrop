import type { Request, Response } from 'express';
import type Stripe from 'stripe';
import { getStripe } from '../services/stripeClient';
import {
  recordStripePayoutFromWebhook,
  reconcileTransferFromStripeObject,
  syncConnectAccountToCourierDoc,
} from '../services/stripeConnect';

export async function stripeWebhookHandler(req: Request, res: Response): Promise<void> {
  const secret = process.env.STRIPE_WEBHOOK_SECRET?.trim();
  if (!secret) {
    console.error('stripeWebhook: STRIPE_WEBHOOK_SECRET not set');
    res.status(500).send('Webhook not configured');
    return;
  }

  const sig = req.headers['stripe-signature'];
  if (!sig || typeof sig !== 'string') {
    res.status(400).send('Missing stripe-signature');
    return;
  }

  const rawBody =
    (req as Request & { rawBody?: Buffer }).rawBody ??
    (Buffer.isBuffer(req.body) ? (req.body as Buffer) : undefined);
  if (!rawBody) {
    console.error('stripeWebhook: missing raw body');
    res.status(400).send('Missing raw body');
    return;
  }

  let stripe;
  try {
    stripe = getStripe();
  } catch (e) {
    console.error('stripeWebhook: Stripe client', e);
    res.status(500).send('Stripe not configured');
    return;
  }

  let event: ReturnType<typeof stripe.webhooks.constructEvent>;
  try {
    event = stripe.webhooks.constructEvent(rawBody, sig, secret);
  } catch (err) {
    console.error('stripeWebhook: signature verification failed', err);
    res.status(400).send(`Webhook Error`);
    return;
  }

  try {
    switch (event.type) {
      case 'payment_intent.amount_capturable_updated':
      case 'payment_intent.succeeded':
      case 'payment_intent.payment_failed':
      case 'payment_intent.canceled':
        console.log('stripeWebhook:', event.type, (event.data.object as { id?: string })?.id);
        break;
      case 'account.updated': {
        const account = event.data.object as Stripe.Account;
        await syncConnectAccountToCourierDoc(account.id);
        break;
      }
      case 'transfer.reversed': {
        const transfer = event.data.object as Stripe.Transfer;
        await reconcileTransferFromStripeObject(transfer);
        break;
      }
      case 'payout.paid':
      case 'payout.failed':
      case 'payout.updated': {
        const payout = event.data.object as import('stripe').Stripe.Payout;
        const acct =
          typeof event.account === 'string' && event.account.startsWith('acct_')
            ? event.account
            : null;
        if (acct) {
          await recordStripePayoutFromWebhook(acct, payout);
        } else {
          console.log('stripeWebhook:', event.type, payout.id, '(no event.account for Connect)');
        }
        break;
      }
      case 'charge.refunded':
      case 'charge.dispute.created':
      case 'charge.dispute.closed':
        console.log('stripeWebhook:', event.type, (event.data.object as { id?: string }).id);
        break;
      default:
        break;
    }
  } catch (e) {
    console.error('stripeWebhook: handler error', event.type, e);
    res.status(500).send('Webhook handler failed');
    return;
  }

  res.json({ received: true });
}
