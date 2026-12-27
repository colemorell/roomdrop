import { HttpsError, type CallableRequest } from 'firebase-functions/v2/https';
import { FieldValue, Timestamp } from 'firebase-admin/firestore';
import { COLLECTIONS } from '@roomdrop/shared';
import { requireStaffOrAdmin } from '../auth/verifyAdmin';
import { db } from '../config';
import {
  countRecipientsWithFcm,
  resolveEngagementRecipientUids,
} from '../engagement/engagementAudience';
import type { EngagementAudience, EngagementCampusRule } from '../engagement/types';

function parseAudience(raw: unknown): EngagementAudience {
  if (!raw || typeof raw !== 'object') {
    throw new HttpsError('invalid-argument', 'audience is required');
  }
  const o = raw as Record<string, unknown>;
  const entireApp = o.entireApp === true;
  const campusesRaw = o.campuses;
  const campuses: EngagementCampusRule[] = [];
  if (Array.isArray(campusesRaw)) {
    for (const row of campusesRaw) {
      if (!row || typeof row !== 'object') continue;
      const r = row as Record<string, unknown>;
      const campusId = typeof r.campusId === 'string' ? r.campusId.trim().slice(0, 64) : '';
      if (!campusId) continue;
      const bidsRaw = r.buildingIds;
      const buildingIds: string[] = [];
      if (Array.isArray(bidsRaw)) {
        for (const b of bidsRaw) {
          if (typeof b === 'string' && b.trim()) buildingIds.push(b.trim().slice(0, 128));
        }
      }
      campuses.push({ campusId, buildingIds: buildingIds.length ? buildingIds : undefined });
    }
  }
  if (!entireApp && campuses.length === 0) {
    throw new HttpsError('invalid-argument', 'Select at least one campus or entire-app audience.');
  }
  return { entireApp, campuses };
}

export async function previewEngagementAudienceHandler(
  request: CallableRequest<{ audience?: EngagementAudience }>
): Promise<{ recipientUidCount: number; withFcmCount: number }> {
  await requireStaffOrAdmin(request);
  const audience = parseAudience(request.data?.audience);
  const { uids, fcmPrefiltered } = await resolveEngagementRecipientUids(db, audience);
  const withFcm = fcmPrefiltered ? uids.size : await countRecipientsWithFcm(db, uids);
  return { recipientUidCount: uids.size, withFcmCount: withFcm };
}

type ArticlePayload = {
  title: string;
  cardBody: string;
  imageUrl: string;
  articleSections: Array<{ heading?: string; body: string }>;
  sortIndex?: number;
  ctaLabel?: string;
  ctaUrl?: string;
};

export async function scheduleEngagementCampaignHandler(
  request: CallableRequest<{
    pushTitle?: string;
    pushBody?: string;
    scheduledAtMs?: unknown;
    audience?: EngagementAudience;
    includeArticle?: unknown;
    article?: ArticlePayload | null;
  }>
): Promise<{ campaignId: string; whatsNewId: string | null; recipientCountEstimate: number }> {
  const uid = await requireStaffOrAdmin(request);
  const title =
    typeof request.data?.pushTitle === 'string' ? request.data.pushTitle.trim().slice(0, 120) : '';
  const body =
    typeof request.data?.pushBody === 'string' ? request.data.pushBody.trim().slice(0, 500) : '';
  if (!title || !body) {
    throw new HttpsError('invalid-argument', 'Push title and body are required.');
  }
  const msRaw = request.data?.scheduledAtMs;
  const scheduledMs = typeof msRaw === 'number' && Number.isFinite(msRaw) ? msRaw : NaN;
  if (!Number.isFinite(scheduledMs) || scheduledMs < Date.now() - 60_000) {
    throw new HttpsError('invalid-argument', 'scheduledAtMs must be a future time (epoch ms).');
  }
  const audience = parseAudience(request.data?.audience);
  const includeArticle = request.data?.includeArticle === true;
  const article = request.data?.article;

  const { uids, fcmPrefiltered } = await resolveEngagementRecipientUids(db, audience);
  const recipientCountEstimate = fcmPrefiltered
    ? uids.size
    : await countRecipientsWithFcm(db, uids);

  const campaignRef = db.collection(COLLECTIONS.engagementCampaigns).doc();
  const scheduledAt = Timestamp.fromMillis(scheduledMs);

  let whatsNewId: string | null = null;
  const batch = db.batch();

  if (includeArticle) {
    if (!article || typeof article !== 'object') {
      throw new HttpsError(
        'invalid-argument',
        'Article fields are required when includeArticle is true.'
      );
    }
    const t = typeof article.title === 'string' ? article.title.trim() : '';
    const cb = typeof article.cardBody === 'string' ? article.cardBody.trim() : '';
    const img = typeof article.imageUrl === 'string' ? article.imageUrl.trim() : '';
    if (!t || !cb || !img) {
      throw new HttpsError(
        'invalid-argument',
        'Article title, card body, and image URL are required.'
      );
    }
    const sections = Array.isArray(article.articleSections) ? article.articleSections : [];
    const filtered = sections
      .filter((s) => s && typeof s.body === 'string' && s.body.trim())
      .map((s) => ({
        heading: typeof s.heading === 'string' ? s.heading.trim() : '',
        body: s.body.trim(),
      }));
    if (!filtered.length) {
      throw new HttpsError('invalid-argument', 'Add at least one article section with body text.');
    }
    const sortIndex = typeof article.sortIndex === 'number' ? article.sortIndex : 0;
    const wRef = db.collection(COLLECTIONS.whatsNew).doc();
    whatsNewId = wRef.id;
    const audienceMap = {
      entireApp: audience.entireApp,
      campuses: audience.campuses.map((c) => ({
        campusId: c.campusId,
        ...(c.buildingIds?.length ? { buildingIds: c.buildingIds } : {}),
      })),
    };
    batch.set(wRef, {
      title: t.slice(0, 200),
      cardBody: cb.slice(0, 500),
      imageUrl: img,
      articleSections: filtered,
      sortIndex,
      published: false,
      engagementAudience: audienceMap,
      scheduledEngagementCampaignId: campaignRef.id,
      createdAt: FieldValue.serverTimestamp(),
      updatedAt: FieldValue.serverTimestamp(),
      ...(article.ctaLabel?.trim() ? { ctaLabel: article.ctaLabel.trim().slice(0, 80) } : {}),
      ...(article.ctaUrl?.trim()?.startsWith('https://')
        ? { ctaUrl: article.ctaUrl.trim().slice(0, 500) }
        : {}),
    });
  }

  batch.set(campaignRef, {
    pushTitle: title,
    pushBody: body,
    scheduledAt,
    status: 'scheduled',
    audience: {
      entireApp: audience.entireApp,
      campuses: audience.campuses,
    },
    ...(whatsNewId ? { whatsNewId } : {}),
    recipientCountEstimate,
    createdAt: FieldValue.serverTimestamp(),
    updatedAt: FieldValue.serverTimestamp(),
    createdByUid: uid,
  });

  await batch.commit();

  return { campaignId: campaignRef.id, whatsNewId, recipientCountEstimate };
}

export async function cancelEngagementCampaignHandler(
  request: CallableRequest<{ campaignId?: string }>
): Promise<{ ok: true }> {
  await requireStaffOrAdmin(request);
  const id = typeof request.data?.campaignId === 'string' ? request.data.campaignId.trim() : '';
  if (!id) {
    throw new HttpsError('invalid-argument', 'campaignId required');
  }
  const ref = db.collection(COLLECTIONS.engagementCampaigns).doc(id);
  const snap = await ref.get();
  if (!snap.exists) {
    throw new HttpsError('not-found', 'Campaign not found');
  }
  const status = snap.data()?.status as string | undefined;
  if (status !== 'scheduled') {
    throw new HttpsError('failed-precondition', 'Only scheduled campaigns can be cancelled.');
  }
  await ref.update({
    status: 'cancelled',
    updatedAt: FieldValue.serverTimestamp(),
  });
  const wid = snap.data()?.whatsNewId as string | undefined;
  if (wid) {
    await db
      .collection(COLLECTIONS.whatsNew)
      .doc(wid)
      .delete()
      .catch(() => undefined);
  }
  return { ok: true };
}
