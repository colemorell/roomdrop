import { defineSecret } from 'firebase-functions/params';

export const twilioAuthToken = defineSecret('TWILIO_AUTH_TOKEN');

export const twilioAccountSid = defineSecret('TWILIO_ACCOUNT_SID');

export const resendApiKey = defineSecret('RESEND_API_KEY');

export const stripeSecretKey = defineSecret('STRIPE_SECRET_KEY');

export const stripePublishableKey = defineSecret('STRIPE_PUBLISHABLE_KEY');

export const stripeWebhookSecret = defineSecret('STRIPE_WEBHOOK_SECRET');

export const mapboxAccessToken = defineSecret('MAPBOX_ACCESS_TOKEN');

export const openaiApiKey = defineSecret('OPENAI_API_KEY');

export const googlePlacesApiKey = defineSecret('GOOGLE_PLACES_API_KEY');

export const recaptchaSecretKey = defineSecret('RECAPTCHA_SECRET_KEY');
