#!/usr/bin/env bash
# Stores Firebase Functions secrets in Google Secret Manager, one prompt per secret.
#
#   FIREBASE_PROJECT=my-project npm run functions:secrets:set
#   FIREBASE_PROJECT=my-project npm run functions:secrets:set -- STRIPE_SECRET_KEY
set -euo pipefail

PROJECT="${FIREBASE_PROJECT:?Set FIREBASE_PROJECT to your Firebase project id}"

SECRETS=(
  TWILIO_AUTH_TOKEN
  TWILIO_ACCOUNT_SID
  RESEND_API_KEY
  STRIPE_SECRET_KEY
  STRIPE_PUBLISHABLE_KEY
  STRIPE_WEBHOOK_SECRET
  MAPBOX_ACCESS_TOKEN
  OPENAI_API_KEY
  GOOGLE_PLACES_API_KEY
  RECAPTCHA_SECRET_KEY
)

if [[ ! -t 0 ]]; then
  echo "Run this in an interactive terminal." >&2
  exit 1
fi

if [[ $# -gt 0 ]]; then
  SECRETS=("$@")
fi

for name in "${SECRETS[@]}"; do
  IFS= read -rsp "${name} (Enter to skip): " value
  echo
  if [[ -z "${value// }" ]]; then
    continue
  fi
  printf '%s' "$value" |
    firebase functions:secrets:set "$name" --project "$PROJECT" --data-file -
done

echo "Done. Redeploy functions to pick up the new values."
