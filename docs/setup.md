# Running it yourself

You need Node 22 and your own Firebase project. Some features also need keys for Stripe, Twilio, Mapbox, Resend, Google Places, OpenAI or reCAPTCHA. No keys are included.

The code is not maintained and has no automated tests. Web addresses and support contacts are placeholders.

```bash
npm install
npm run typecheck
```

## Web apps

Copy the example settings and fill in your Firebase values.

```bash
cp dashboard/.env.local.example dashboard/.env.local
cp order/.env.local.example order/.env.local
npm run dev:dashboard
npm run dev:order
```

## Backend

You need the [Firebase CLI](https://firebase.google.com/docs/cli). The variables are listed in [`backend/.env.example`](../backend/.env.example).

```bash
FIREBASE_PROJECT=your-project-id npm run functions:secrets:set
firebase deploy --project your-project-id
```

Settings that aren't secret, such as `TWILIO_WEBHOOK_PUBLIC_URL`, go in `backend/.env`.

## iOS

1. Copy `ios/GoogleService-Info.example.plist` to `ios/RoomDrop/GoogleService-Info.plist` and fill in your Firebase values.
2. Open `ios/RoomDrop.xcodeproj` in Xcode 26 or later. The app targets iOS 26.1.
3. Set your team ID, and replace the placeholder bundle identifiers, URL scheme and Apple Pay merchant ID with your own.
