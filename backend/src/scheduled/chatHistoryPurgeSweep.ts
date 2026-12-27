import { getDatabase } from 'firebase-admin/database';
import { db } from '../config';

export async function chatHistoryPurgeSweepHandler(): Promise<void> {
  const now = Date.now();
  let snap;
  try {
    snap = await db.collection('orderChatMeta').where('purgeAfterMs', '<', now).limit(100).get();
  } catch (e) {
    console.error('[chatHistoryPurgeSweep] Firestore query failed:', e);
    return;
  }

  if (snap.empty) return;

  const rtdb = getDatabase();
  const batch = db.batch();

  for (const doc of snap.docs) {
    try {
      await rtdb.ref(`orderChats/${doc.id}`).remove();
    } catch (e) {
      console.error(`[chatHistoryPurgeSweep] RTDB remove failed for ${doc.id}:`, e);
      continue;
    }
    batch.delete(doc.ref);
  }

  try {
    await batch.commit();
  } catch (e) {
    console.error('[chatHistoryPurgeSweep] Firestore batch commit failed:', e);
  }
}
