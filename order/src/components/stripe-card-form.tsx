'use client';

import { useState } from 'react';
import { CardElement, useStripe, useElements } from '@stripe/react-stripe-js';
import { cn } from '@/lib/utils';
import { LoadingSpinner } from './loading-spinner';

type Props = {
  clientSecret: string;
  amountCents: number;
  onSuccess: (paymentIntentId: string) => void;
  onError: (msg: string) => void;
  disabled?: boolean;
};

const CARD_ELEMENT_OPTIONS = {
  style: {
    base: {
      fontSize: '16px',
      fontFamily: 'inherit',
      color: '#171717',
      '::placeholder': { color: '#737373' },
    },
    invalid: { color: '#e10000' },
  },
  hidePostalCode: false,
};

export function StripeCardForm({ clientSecret, amountCents, onSuccess, onError, disabled }: Props) {
  const stripe = useStripe();
  const elements = useElements();
  const [busy, setBusy] = useState(false);
  const [focused, setFocused] = useState(false);

  async function handleSubmit(e: React.FormEvent) {
    e.preventDefault();
    if (!stripe || !elements) return;

    setBusy(true);
    try {
      const cardEl = elements.getElement(CardElement);
      if (!cardEl) throw new Error('Card element not mounted');

      const { error, paymentIntent } = await stripe.confirmCardPayment(clientSecret, {
        payment_method: { card: cardEl },
      });

      if (error) {
        onError(error.message ?? 'Payment failed');
        return;
      }
      if (paymentIntent?.id) {
        onSuccess(paymentIntent.id);
      } else {
        onError('Payment did not complete. Please try again.');
      }
    } catch (e: unknown) {
      onError(e instanceof Error ? e.message : 'Payment failed');
    } finally {
      setBusy(false);
    }
  }

  const label = busy ? 'Authorizing...' : `Place order · $${(amountCents / 100).toFixed(2)}`;

  return (
    <form onSubmit={(e) => void handleSubmit(e)} className="space-y-4">
      <div
        className={cn(
          'rounded-xl border bg-white px-4 py-3.5 transition-shadow',
          focused ? 'border-foreground shadow-sm' : 'border-border'
        )}
      >
        <CardElement
          options={CARD_ELEMENT_OPTIONS}
          onFocus={() => setFocused(true)}
          onBlur={() => setFocused(false)}
        />
      </div>

      <button
        type="submit"
        disabled={!stripe || busy || disabled}
        className="flex w-full items-center justify-center gap-2 rounded-full bg-[#e10000] py-3.5 text-[15px] font-semibold text-white transition-[filter] hover:brightness-90 disabled:opacity-50"
      >
        {busy && <LoadingSpinner size={16} />}
        {label}
      </button>
    </form>
  );
}
