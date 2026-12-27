# Architecture

RoomDrop has three clients and one Firebase backend. The clients read live data directly from Firestore and the Realtime Database, limited by security rules. Anything that involves money, phone numbers or assigning a runner goes through a Cloud Function.

```mermaid
flowchart LR
  ios[iOS app] --> fn[Cloud Functions]
  order[Order web app] --> fn
  dash[Dashboard] --> fn
  ios & order & dash <--> fs[(Firestore)]
  ios & order <--> rtdb[(Realtime Database)]
  fn --> fs & rtdb
  sms[Delivery app texts] --> twilio[Twilio] --> fn
  fn <--> stripe[Stripe]
  fn --> fcm[Push notifications]
```

## Backend

[`backend/src/index.ts`](../backend/src/index.ts) exports 83 functions:

| Kind              | Count | Notes                                                    |
| ----------------- | ----- | -------------------------------------------------------- |
| Callable          | 73    | Called by the three clients                              |
| HTTP              | 2     | Twilio and Stripe webhooks, both with signature checks   |
| Scheduled         | 4     | See below                                                |
| Database triggers | 4     | Runner applications, orders, role changes, chat messages |

| Schedule        | Job                                                                      |
| --------------- | ------------------------------------------------------------------------ |
| Every minute    | `masterSweep`: tip windows, timeouts, campaigns, reminders and check-ins |
| Every 5 minutes | Return expired phone numbers to the pool                                 |
| Every 6 hours   | Expire VIP status                                                        |
| Every 24 hours  | Delete chats older than 30 days                                          |

`masterSweep` runs six small jobs in one function. The [quota incident](cloud-run-quota-incident.md) explains why.

## Data

Orders live under the customer at `users/{uid}/orders/{orderId}`. Runner profiles are in `couriers`, reserved numbers in `twilioNumbers`, and each number's link to an order in `orderSessions`. Buildings and access edges are subcollections of `campuses`.

The Realtime Database holds the two things that change quickly: chat messages and the runner's location. The server writes a `meta` node for each order, and the database rules use it to decide who can read or write there.

Rules are in [`firestore.rules`](../backend/firestore.rules), [`storage.rules`](../backend/storage.rules) and [`database.rules.json`](../database.rules.json).

## Roles

An account is a `user`, `courier` or `admin`, with separate flags for staff, developers and banned runners. Roles are stored in Firestore and copied to auth claims, because the Storage rules rely on claims.

Guests can look around the iOS app through anonymous sign-in. They need a phone number to place an order.

## Building access

Each campus has a directed graph. An edge from one building to another means a key to the first also opens the second. A runner's reachable buildings are found with a breadth-first search from the keys they hold.

The same function decides which drops a runner sees, which they can accept and who gets notified. Staff edit the graph on a canvas in the dashboard.

## Live updates on iOS

While delivering, the runner's app sends its latest position about every two seconds. The customer sees it on a map. A Live Activity shows order progress on the Lock Screen; the app updates it locally from a Firestore listener.

## Known gaps

- The Live Activity stops updating when iOS suspends the app, because it has no push updates.
- The runner's marker jumps between positions instead of moving smoothly.
- Deleting an account removes the sign-in only. Profile data and uploads stay.
