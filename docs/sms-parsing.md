# SMS parsing

RoomDrop had no access to a delivery API. It did have the texts that delivery apps send to the recipient of an order. Each drop was given its own phone number, so any text to that number belonged to that order.

## From text to update

1. Twilio posts the message to [`twilioInboundSmsWebhook.ts`](../backend/src/handlers/twilioInboundSmsWebhook.ts), which checks the signature.
2. The receiving number identifies the session and order.
3. The raw message is saved.
4. The parser extracts what it can and suggests a new order status.
5. The status changes only if the state table allows the move.

## What the parser reads

[`parseInboundSms.ts`](../packages/shared/src/sms/parseInboundSms.ts) uses plain rules, with no model involved:

| Field         | Approach                                                     |
| ------------- | ------------------------------------------------------------ |
| Tracking link | Matches known hosts, and repairs links broken after a slash  |
| Name          | Looks for the recipient, and leaves it blank for gift orders |
| ETA           | Patterns for single times, ranges and "arriving by" phrases  |
| Restaurant    | Best guess, always marked low confidence                     |
| Status        | Phrases for delays, pickup, delivery and cancellation        |

Link, name and ETA each get a confidence level. Their average is stored with the order for debugging and does not affect the result.

## Trust

Anyone can text a phone number. A text can move an order forward or mark it delayed, but it can never complete or cancel one. Those steps need the customer, the runner, staff or a timeout.

## Known gaps

- The rules were written for one delivery app's wording.
- The restaurant guess can pick up extra words from the sentence.
- A message that Twilio delivers twice is processed twice.
