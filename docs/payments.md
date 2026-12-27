# Payments

Customers paid by card or Apple Pay. Runners were paid through Stripe Connect.

| Item         | Amount                      |
| ------------ | --------------------------- |
| Drop fee     | $3.99                       |
| Runner share | $3.00                       |
| Tip          | $0 to $3, all to the runner |

The screenshots in the README show an earlier $4.00 rate. A drop that goes back on the list after a runner cancels pays $0.50 more.

## Charging the customer

1. **Hold.** Placing an order authorizes $3.99 without charging it. The server checks the owner, amount and status of the payment, and that no other order has used it.
2. **Tip window.** Tipping opens when a runner is assigned and closes five minutes after delivery.
3. **Capture.** When the window closes, a scheduled job raises the authorization to cover any tip and captures the total. If the card issuer refuses the increase, only the base fee is captured.

Canceling before capture releases the hold.

## Paying the runner

Runner payouts are behind a setting that is off by default.

After capture, the runner's share and tip are sent as separate Stripe transfers. Each has an idempotency key based on the order ID, so a retry can't pay twice. Transfers come from the platform balance, so they don't wait for the customer's charge to settle.

A runner without a payout account can still earn. Their share and tip are queued until they finish setup.

Cash-outs are started by the runner. The balance is reduced in a transaction before Stripe is called, and restored if the payout fails.

SSN digits and bank details are passed to Stripe and are not stored in RoomDrop's database.

## Free drops

New customers could get a free first drop. Paid drops also earned 10 points each, and 100 points bought a free one. Runners were paid in full for free drops.

## Known gaps

- A delivery transfer that fails after capture is logged, not retried.
- Not every card supports raising an authorization, so some tips may not go through.
