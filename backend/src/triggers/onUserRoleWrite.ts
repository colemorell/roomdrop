import { onDocumentWritten } from 'firebase-functions/v2/firestore';
import { getAuth } from 'firebase-admin/auth';

const region = process.env.FUNCTIONS_REGION ?? 'us-central1';

// Storage rules cannot read Firestore here, so roles are mirrored to auth claims.
export const onUserRoleWrite = onDocumentWritten(
  {
    document: 'users/{uid}',
    region,
    cpu: 0.5,
  },
  async (event) => {
    const uid = event.params.uid as string;
    const before = event.data?.before?.exists
      ? (event.data.before.data() as Record<string, unknown>)
      : null;
    const after = event.data?.after?.exists
      ? (event.data.after.data() as Record<string, unknown>)
      : null;

    const roleBefore = before?.role ?? null;
    const roleAfter = after?.role ?? null;
    const staffBefore = before?.staff ?? false;
    const staffAfter = after?.staff ?? false;

    if (roleBefore === roleAfter && staffBefore === staffAfter) return;

    const auth = getAuth();
    const claims: Record<string, unknown> = {};

    if (roleAfter === 'admin') claims.role = 'admin';
    if (staffAfter === true) claims.staff = true;

    await auth.setCustomUserClaims(uid, claims);
    console.log('onUserRoleWrite: updated claims uid=%s claims=%j', uid, claims);
  }
);
