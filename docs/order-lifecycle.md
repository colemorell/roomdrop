# Order lifecycle

Order states and the moves allowed between them are defined once, in [`status.ts`](../packages/shared/src/order/status.ts), and shared by the backend and the dashboard.

```mermaid
stateDiagram-v2
  [*] --> awaiting_order_text
  awaiting_order_text --> order_detected: first text arrives
  order_detected --> eta_received: text has an ETA
  eta_received --> eta_updated
  order_detected --> courier_assigned
  eta_received --> courier_assigned
  eta_updated --> courier_assigned
  courier_assigned --> delivering
  delivering --> delivered: photo uploaded
  delivered --> [*]
```

This is the usual path. Orders can also be `delayed`, `issue` or `canceled`, and there are optional states for heading to pickup and picking up.

## Creating an order

One transaction reserves a phone number and creates the session and order. Two customers can't be given the same number. The number returns to the pool when the order ends or the session expires, two hours by default.

## Getting a runner

Before a runner can take a drop, a transaction checks that they:

- are an approved runner and not banned
- can reach the building
- have no other active drop
- did not cancel a drop in the last 30 minutes

Runners can also commit to a drop before the first text arrives. They are assigned automatically if the text comes within 30 minutes.

## Timeouts

| Situation                           | Limit      | Result                             |
| ----------------------------------- | ---------- | ---------------------------------- |
| No text from the delivery app       | 20 minutes | Order canceled, card hold released |
| Text arrived but no runner accepted | 15 minutes | Order canceled, card hold released |

## Cancellations

Customers can cancel until a runner is assigned. Repeat cancellations add a wait before the next order: 5 minutes, then 30 minutes, then until the next day (UTC).

If a runner cancels, the drop goes back on the list and the customer keeps their card hold. Relisted drops pay the next runner $0.50 more. The runner waits 30 minutes before taking another. Three avoidable cancellations within 30 days open an issue for staff to review.

## Known gaps

- The heading-to-pickup and picked-up states exist, but the runner app goes straight to `delivering`.
