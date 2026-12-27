<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="assets/logo-dark.png">
    <img src="assets/logo-light.png" alt="RoomDrop" width="420">
  </picture>
</p>

<p align="center">Last-mile food delivery for college dorms, from the lobby to your room.</p>

<p align="center">
  <a href="https://github.com/colemorell/roomdrop/raw/main/assets/roomdrop.mp4"><img src="assets/roomdrop.webp" alt="How RoomDrop worked, in 28 seconds" width="92%"></a>
  <br>
  <a href="https://github.com/colemorell/roomdrop/raw/main/assets/roomdrop.mp4">Download with sound</a>
</p>

<p align="center">
  <img src="assets/screenshots/home.png" alt="Home screen" width="23%">
  <img src="assets/screenshots/tracking.png" alt="Tracking a drop" width="23%">
  <img src="assets/screenshots/runs.png" alt="Runner drop list" width="23%">
  <img src="assets/screenshots/account.png" alt="Account screen" width="23%">
</p>

## The story

My roommate found a cockroach in our living room and texted me to get his food from downstairs. We lived on the fourth floor. When I got back I joked that he owed me five bucks, and he said he'd actually pay that.

I asked the rest of campus in a poll, and about 2,000 people said they would too. I built the first version at a 48-hour hackathon, then launched it at Chapman University in 2026. RoomDrop is no longer running, so here's the code.

## How it worked

1. Pick your building and get a phone number for your order.
2. Order food like normal, using that number.
3. RoomDrop reads the delivery texts and finds a student who can get into your building.
4. They meet the driver and bring the food to your door.

## What's inside

| Folder                                | What it is                         |
| ------------------------------------- | ---------------------------------- |
| [`ios/`](ios)                         | SwiftUI app and Live Activity      |
| [`backend/`](backend)                 | Firebase Functions and rules       |
| [`dashboard/`](dashboard)             | Next.js dashboard                  |
| [`order/`](order)                     | Next.js ordering site              |
| [`packages/shared/`](packages/shared) | Shared types, SMS parser and logic |

Also uses Stripe Connect, Twilio and Mapbox.

## Docs

- [Architecture](docs/architecture.md), including which keys open which buildings
- [Order lifecycle](docs/order-lifecycle.md)
- [Reading orders from texts](docs/sms-parsing.md)
- [Payments and runner payouts](docs/payments.md)
- [The day we ran out of CPU quota](docs/cloud-run-quota-incident.md)
- [Running it yourself](docs/setup.md)

## License

Source-available, not open source. You can read it, run it and learn from it, but not redistribute it or use it commercially. See [LICENSE](LICENSE).
