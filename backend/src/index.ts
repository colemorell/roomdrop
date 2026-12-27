import { onCall, onRequest } from 'firebase-functions/v2/https';
import { onSchedule } from 'firebase-functions/v2/scheduler';
import { acceptOrderForCourierHandler } from './handlers/acceptOrderForCourier';
import { setRunnerHeldKeysHandler } from './handlers/setRunnerHeldKeys';
import { assignCourierToOrderHandler } from './handlers/assignCourierToOrder';
import { createOrderSessionHandler } from './handlers/createOrderSession';
import { setNewDropRequestsPausedHandler } from './handlers/setNewDropRequestsPaused';
import { getNewDropRequestsPausedHandler } from './handlers/getNewDropRequestsPaused';
import { checkBuildingAvailabilityHandler } from './handlers/checkBuildingAvailability';
import { ensureUserProfileHandler } from './handlers/ensureUserProfile';
import { getCourierOrderDetailHandler } from './handlers/getCourierOrderDetail';
import { listCourierOrdersHandler } from './handlers/listCourierOrders';
import { listAvailableCourierOrdersHandler } from './handlers/listAvailableCourierOrders';
import { listPendingDropsForRunnerHandler } from './handlers/listPendingDropsForRunner';
import { commitToPendingDropHandler } from './handlers/commitToPendingDrop';
import { registerFcmTokenHandler } from './handlers/registerFcmToken';
import { setCourierDeliveryPhotoUrlHandler } from './handlers/setCourierDeliveryPhotoUrl';
import { releaseExpiredNumbersHandler } from './handlers/releaseExpiredNumbers';
import { seedTwilioNumbersHandler } from './handlers/seedTwilioNumbers';
import { twilioInboundSmsWebhookHandler } from './handlers/twilioInboundSmsWebhook';
import { updateOrderStatusManualHandler } from './handlers/updateOrderStatusManual';
import { checkRunnerStudentIdAvailableHandler } from './handlers/checkRunnerStudentIdAvailable';
import { ensureOrderChatMetaHandler } from './handlers/ensureOrderChatMeta';
import { getDashboardRunnerLocationsHandler } from './handlers/getDashboardRunnerLocations';
import { sendStaffOrderPushHandler } from './handlers/sendStaffOrderPush';
import { getMapboxTokenHandler } from './handlers/getMapboxToken';
import { parseAccessRoutingHandler } from './handlers/parseAccessRouting';
import { generateWhatsNewDraftHandler } from './handlers/generateWhatsNewDraft';
import { generateAroundCampusDraftHandler } from './handlers/generateAroundCampusDraft';
import {
  cancelEngagementCampaignHandler,
  previewEngagementAudienceHandler,
  scheduleEngagementCampaignHandler,
} from './handlers/engagementCampaign';
import { getOrderRunnerPreviewHandler } from './handlers/getOrderRunnerPreview';
import { getPostDeliveryRatingPromptHandler } from './handlers/getPostDeliveryRatingPrompt';
import { getHomePendingRunnerRatingHandler } from './handlers/getHomePendingRunnerRating';
import { getRunnerProfileForCustomerHandler } from './handlers/getRunnerProfileForCustomer';
import { submitRunnerRatingHandler } from './handlers/submitRunnerRating';
import { getRunnerOwnProfileHandler } from './handlers/getRunnerOwnProfile';
import { getRunnerAccessibleBuildingsHandler } from './handlers/getRunnerAccessibleBuildings';
import { resignAsRunnerHandler } from './handlers/resignAsRunner';
import { setRunnerBannedHandler } from './handlers/setRunnerBanned';
import {
  adminGetRunnerStripeDetailHandler,
  adminMigrateRunnerToCustomHandler,
  adminRemoveRunnerStripeConnectionHandler,
  adminSyncRunnerStripeHandler,
} from './handlers/adminRunnerStripe';
import { getOrderRunnerRatingContextHandler } from './handlers/getOrderRunnerRatingContext';
import { cancelRunnerOrderHandler } from './handlers/cancelRunnerOrder';
import { submitInterceptedCheckResponseHandler } from './handlers/submitInterceptedCheckResponse';
import { vipExpirationSweepHandler } from './scheduled/vipExpirationSweep';
import { masterSweepHandler } from './scheduled/masterSweep';
import { getLoyaltyStatusHandler } from './handlers/getLoyaltyStatus';
import { exchangeLoyaltyPointsForFreeOrderHandler } from './handlers/exchangeLoyaltyPointsForFreeOrder';
import { createLoyaltyOrderHandler } from './handlers/createLoyaltyOrder';
import { createWelcomeCompedOrderHandler } from './handlers/createWelcomeCompedOrder';
import { adminGetLoyaltyHandler, adminUpdateLoyaltyHandler } from './handlers/adminUpdateLoyalty';
import { adminSetDropPlacementCooldownHandler } from './handlers/adminSetDropPlacementCooldown';
import { adminResetWelcomeOfferHandler } from './handlers/adminResetWelcomeOffer';
import { prepareDropPaymentIntentHandler } from './handlers/prepareDropPaymentIntent';
import { cancelDropPaymentIntentHandler } from './handlers/cancelDropPaymentIntent';
import { recordTipHandler } from './handlers/recordTip';
import { getRunnerConnectOnboardingLinkHandler } from './handlers/runnerConnectOnboarding';
import { getRunnerConnectEarningsSummaryHandler } from './handlers/getRunnerConnectEarningsSummary';
import { getRunnerConnectDashboardLinkHandler } from './handlers/getRunnerConnectDashboardLink';
import { getRunnerConnectAccountSessionHandler } from './handlers/getRunnerConnectAccountSession';
import {
  initStripeCustomAccountHandler,
  submitStripePersonalInfoHandler,
  attachStripeBankAccountHandler,
  attachStripeDebitCardHandler,
  acceptStripeTosHandler,
  getStripeAccountStatusHandler,
  setRunnerPayoutPrimaryMethodHandler,
} from './handlers/runnerStripeOnboarding';
import { notifyRunnerCanHeadOutHandler } from './handlers/notifyRunnerCanHeadOut';
import { markRunnerArrivedHandler } from './handlers/markRunnerArrived';
import { stripeWebhookHandler } from './handlers/stripeWebhook';
import { initiateRunnerPayoutHandler } from './handlers/initiateRunnerPayout';
import { chatHistoryPurgeSweepHandler } from './scheduled/chatHistoryPurgeSweep';
import { placeAutocompleteHandler } from './handlers/placeAutocomplete';
import { placeAutocompletePublicHandler } from './handlers/placeAutocompletePublic';
import { submitPublicCampusInterestHandler } from './handlers/submitPublicCampusInterest';
import {
  resendApiKey,
  stripePublishableKey,
  stripeSecretKey,
  stripeWebhookSecret,
  twilioAccountSid,
  twilioAuthToken,
  mapboxAccessToken,
  openaiApiKey,
  googlePlacesApiKey,
  recaptchaSecretKey,
} from './params';

const region = process.env.FUNCTIONS_REGION ?? 'us-central1';

const callable = { region, invoker: 'public' as const, cpu: 0.5 };

const fastCallable = { region, invoker: 'public' as const };

export const refreshMyClaims = onCall(callable, async (request) => {
  const { refreshMyClaimsHandler } = await import('./handlers/refreshMyClaims');
  return refreshMyClaimsHandler(request);
});

export const createOrderSession = onCall(
  { ...fastCallable, secrets: [resendApiKey, stripeSecretKey] },
  async (request) => {
    return createOrderSessionHandler(request);
  }
);

export const setNewDropRequestsPaused = onCall(callable, async (request) => {
  return setNewDropRequestsPausedHandler(request);
});

export const getNewDropRequestsPaused = onCall(callable, async (request) => {
  return getNewDropRequestsPausedHandler(request);
});

export const checkBuildingAvailability = onCall(fastCallable, async (request) => {
  return checkBuildingAvailabilityHandler(request);
});

export const prepareDropPaymentIntent = onCall(
  { ...fastCallable, secrets: [stripeSecretKey, stripePublishableKey] },
  async (request) => {
    return prepareDropPaymentIntentHandler(request);
  }
);

export const cancelDropPaymentIntent = onCall(
  { ...fastCallable, secrets: [stripeSecretKey] },
  async (request) => {
    return cancelDropPaymentIntentHandler(request);
  }
);

export const recordTip = onCall(callable, async (request) => {
  return recordTipHandler(request);
});

export const getRunnerConnectOnboardingLink = onCall(
  { ...callable, secrets: [stripeSecretKey] },
  async (request) => {
    return getRunnerConnectOnboardingLinkHandler(request);
  }
);

export const getRunnerConnectEarningsSummary = onCall(
  { ...callable, secrets: [stripeSecretKey] },
  async (request) => {
    return getRunnerConnectEarningsSummaryHandler(request);
  }
);

export const initiateRunnerPayout = onCall(
  { ...callable, secrets: [stripeSecretKey] },
  async (request) => {
    return initiateRunnerPayoutHandler(request);
  }
);

export const getRunnerConnectDashboardLink = onCall(
  { ...callable, secrets: [stripeSecretKey] },
  async (request) => {
    return getRunnerConnectDashboardLinkHandler(request);
  }
);

export const getRunnerConnectAccountSession = onCall(
  { ...callable, secrets: [stripeSecretKey, stripePublishableKey] },
  async (request) => {
    return getRunnerConnectAccountSessionHandler(request);
  }
);

export const initStripeCustomAccount = onCall(
  { ...callable, secrets: [stripeSecretKey] },
  async (request) => initStripeCustomAccountHandler(request)
);

export const submitStripePersonalInfo = onCall(
  { ...callable, secrets: [stripeSecretKey] },
  async (request) => submitStripePersonalInfoHandler(request)
);

export const attachStripeBankAccount = onCall(
  { ...callable, secrets: [stripeSecretKey] },
  async (request) => attachStripeBankAccountHandler(request)
);

export const attachStripeDebitCard = onCall(
  { ...callable, secrets: [stripeSecretKey] },
  async (request) => attachStripeDebitCardHandler(request)
);

export const acceptStripeTos = onCall(
  { ...callable, secrets: [stripeSecretKey] },
  async (request) => acceptStripeTosHandler(request)
);

export const getStripeAccountStatus = onCall(
  { ...callable, secrets: [stripeSecretKey] },
  async (request) => getStripeAccountStatusHandler(request)
);

export const setRunnerPayoutPrimaryMethod = onCall(
  { ...callable, secrets: [stripeSecretKey] },
  async (request) => setRunnerPayoutPrimaryMethodHandler(request)
);

export const notifyRunnerCanHeadOut = onCall(callable, async (request) => {
  return notifyRunnerCanHeadOutHandler(request);
});

export const markRunnerArrived = onCall(callable, async (request) => {
  return markRunnerArrivedHandler(request);
});

export const registerFcmToken = onCall(callable, async (request) => {
  return registerFcmTokenHandler(request);
});

export const getMapboxToken = onCall(
  { ...callable, secrets: [mapboxAccessToken] },
  async (request) => {
    return getMapboxTokenHandler(request);
  }
);

export const placeAutocomplete = onCall(
  { ...callable, secrets: [googlePlacesApiKey] },
  async (request) => {
    return placeAutocompleteHandler(request);
  }
);

export const parseAccessRouting = onCall(
  { ...callable, secrets: [openaiApiKey] },
  async (request) => parseAccessRoutingHandler(request)
);

export const generateWhatsNewDraft = onCall(
  { ...callable, secrets: [openaiApiKey] },
  async (request) => generateWhatsNewDraftHandler(request)
);

export const generateAroundCampusDraft = onCall(
  { ...callable, secrets: [openaiApiKey] },
  async (request) => generateAroundCampusDraftHandler(request)
);

export const previewEngagementAudience = onCall(callable, async (request) => {
  return previewEngagementAudienceHandler(request);
});

export const scheduleEngagementCampaign = onCall(callable, async (request) => {
  return scheduleEngagementCampaignHandler(request);
});

export const cancelEngagementCampaign = onCall(callable, async (request) => {
  return cancelEngagementCampaignHandler(request);
});

export const acceptOrderForCourier = onCall(fastCallable, async (request) => {
  return acceptOrderForCourierHandler(request);
});

export const setRunnerHeldKeys = onCall(callable, async (request) => {
  return setRunnerHeldKeysHandler(request);
});

export const getCourierOrderDetail = onCall(callable, async (request) => {
  return getCourierOrderDetailHandler(request);
});

export const listCourierOrders = onCall(callable, async (request) => {
  return listCourierOrdersHandler(request);
});

export const listAvailableCourierOrders = onCall(fastCallable, async (request) => {
  return listAvailableCourierOrdersHandler(request);
});

export const listPendingDropsForRunner = onCall(callable, async (request) => {
  return listPendingDropsForRunnerHandler(request);
});

export const commitToPendingDrop = onCall(fastCallable, async (request) => {
  return commitToPendingDropHandler(request);
});

export const setCourierDeliveryPhotoUrl = onCall(
  { ...callable, secrets: [stripeSecretKey] },
  async (request) => {
    return setCourierDeliveryPhotoUrlHandler(request);
  }
);

export const ensureOrderChatMeta = onCall(callable, async (request) => {
  return ensureOrderChatMetaHandler(request);
});

export const getOrderRunnerPreview = onCall(callable, async (request) => {
  return getOrderRunnerPreviewHandler(request);
});

export const getPostDeliveryRatingPrompt = onCall(callable, async (request) => {
  return getPostDeliveryRatingPromptHandler(request);
});

export const getHomePendingRunnerRating = onCall(callable, async (request) => {
  return getHomePendingRunnerRatingHandler(request);
});

export const getRunnerProfileForCustomer = onCall(callable, async (request) => {
  return getRunnerProfileForCustomerHandler(request);
});

export const submitRunnerRating = onCall(callable, async (request) => {
  return submitRunnerRatingHandler(request);
});

export const getRunnerOwnProfile = onCall(callable, async (request) => {
  return getRunnerOwnProfileHandler(request);
});

export const getRunnerAccessibleBuildings = onCall(callable, async (request) => {
  return getRunnerAccessibleBuildingsHandler(request);
});

export const resignAsRunner = onCall(callable, async (request) => {
  return resignAsRunnerHandler(request);
});

export const setRunnerBanned = onCall(callable, async (request) => {
  return setRunnerBannedHandler(request);
});

export const adminGetRunnerStripeDetail = onCall(
  { ...callable, secrets: [stripeSecretKey] },
  async (request) => adminGetRunnerStripeDetailHandler(request)
);

export const adminSyncRunnerStripe = onCall(
  { ...callable, secrets: [stripeSecretKey] },
  async (request) => adminSyncRunnerStripeHandler(request)
);

export const adminRemoveRunnerStripeConnection = onCall(
  { ...callable, secrets: [stripeSecretKey] },
  async (request) => adminRemoveRunnerStripeConnectionHandler(request)
);

export const adminMigrateRunnerToCustom = onCall(
  { ...callable, secrets: [stripeSecretKey] },
  async (request) => adminMigrateRunnerToCustomHandler(request)
);

export const getOrderRunnerRatingContext = onCall(callable, async (request) => {
  return getOrderRunnerRatingContextHandler(request);
});

export const ensureUserProfile = onCall(callable, async (request) => {
  return ensureUserProfileHandler(request);
});

export const checkRunnerStudentIdAvailable = onCall(callable, async (request) => {
  return checkRunnerStudentIdAvailableHandler(request);
});

export const cancelRunnerOrder = onCall(callable, async (request) => {
  return cancelRunnerOrderHandler(request);
});

export const submitInterceptedCheckResponse = onCall(callable, async (request) => {
  return submitInterceptedCheckResponseHandler(request);
});

export const assignCourierToOrder = onCall(callable, async (request) => {
  return assignCourierToOrderHandler(request);
});

export const updateOrderStatusManual = onCall(
  { ...callable, secrets: [stripeSecretKey] },
  async (request) => {
    return updateOrderStatusManualHandler(request);
  }
);

export const getDashboardRunnerLocations = onCall(callable, async (request) => {
  return getDashboardRunnerLocationsHandler(request);
});

export const sendStaffOrderPush = onCall(callable, async (request) => {
  return sendStaffOrderPushHandler(request);
});

export const seedTwilioNumbers = onCall(callable, async (request) => {
  return seedTwilioNumbersHandler(request);
});

export const releaseExpiredNumbers = onSchedule(
  { schedule: 'every 5 minutes', region, timeZone: 'Etc/UTC', cpu: 0.5 },
  async () => {
    await releaseExpiredNumbersHandler();
  }
);

export const masterSweep = onSchedule(
  {
    schedule: 'every 1 minutes',
    region,
    timeZone: 'Etc/UTC',
    cpu: 0.5,
    secrets: [stripeSecretKey],
  },
  async () => {
    await masterSweepHandler();
  }
);

export const getLoyaltyStatus = onCall(callable, async (request) => {
  return getLoyaltyStatusHandler(request);
});

export const exchangeLoyaltyPointsForFreeOrder = onCall(callable, async (request) => {
  return exchangeLoyaltyPointsForFreeOrderHandler(request);
});

export const createLoyaltyOrder = onCall(callable, async (request) => {
  return createLoyaltyOrderHandler(request);
});

export const createWelcomeCompedOrder = onCall(callable, async (request) => {
  return createWelcomeCompedOrderHandler(request);
});

export const adminGetLoyalty = onCall(callable, async (request) => {
  return adminGetLoyaltyHandler(request);
});

export const adminUpdateLoyalty = onCall(callable, async (request) => {
  return adminUpdateLoyaltyHandler(request);
});

export const adminSetDropPlacementCooldown = onCall(callable, async (request) => {
  return adminSetDropPlacementCooldownHandler(request);
});

export const adminResetWelcomeOffer = onCall(callable, async (request) => {
  return adminResetWelcomeOfferHandler(request);
});

export const submitPublicCampusInterest = onCall(
  { ...callable, secrets: [recaptchaSecretKey] },
  async (request) => {
    return submitPublicCampusInterestHandler(request);
  }
);

export const placeAutocompletePublic = onCall(
  { ...callable, secrets: [googlePlacesApiKey] },
  async (request) => {
    return placeAutocompletePublicHandler(request);
  }
);

export const vipExpirationSweep = onSchedule(
  { schedule: 'every 6 hours', region, timeZone: 'Etc/UTC', cpu: 0.5 },
  async () => {
    await vipExpirationSweepHandler();
  }
);

export const chatHistoryPurgeSweep = onSchedule(
  { schedule: 'every 24 hours', region, timeZone: 'Etc/UTC', cpu: 0.5 },
  async () => {
    await chatHistoryPurgeSweepHandler();
  }
);

export { onRunnerApplicationWrite } from './triggers/onRunnerApplicationWrite';
export { onUserOrderWrite } from './triggers/onUserOrderWrite';
export { onOrderChatMessageCreated } from './triggers/onOrderChatMessageCreated';
export { onUserRoleWrite } from './triggers/onUserRoleWrite';

export const twilioInboundSmsWebhook = onRequest(
  {
    region,
    cors: false,
    invoker: 'public',
    cpu: 0.5,
    secrets: [twilioAuthToken, twilioAccountSid],
  },
  async (req, res) => {
    try {
      await twilioInboundSmsWebhookHandler(req, res);
    } catch (e) {
      console.error(e);
      if (!res.headersSent) {
        res.status(500).send('Internal error');
      }
    }
  }
);

export const stripeWebhook = onRequest(
  {
    region,
    cors: false,
    invoker: 'public',
    cpu: 0.5,
    secrets: [stripeSecretKey, stripeWebhookSecret],
  },
  async (req, res) => {
    try {
      await stripeWebhookHandler(req, res);
    } catch (e) {
      console.error(e);
      if (!res.headersSent) {
        res.status(500).send('Internal error');
      }
    }
  }
);
