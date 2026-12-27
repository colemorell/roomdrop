import { initializeApp, getApps, type FirebaseApp } from 'firebase/app';
import { getAuth, type Auth } from 'firebase/auth';
import { getFirestore, type Firestore } from 'firebase/firestore';
import { getFunctions, connectFunctionsEmulator, type Functions } from 'firebase/functions';
import { getDatabase, type Database } from 'firebase/database';
import { getFirebaseWebConfig } from './firebaseWebConfig';

const region = process.env.NEXT_PUBLIC_FIREBASE_FUNCTIONS_REGION ?? 'us-central1';

let app: FirebaseApp | undefined;
let authTestModeConfigured = false;

export function getFirebaseApp(): FirebaseApp {
  if (typeof window === 'undefined') throw new Error('Firebase client is browser-only');
  if (!app) {
    const cfg = getFirebaseWebConfig();
    app = getApps().length ? getApps()[0]! : initializeApp(cfg);
  }
  return app;
}

export function getAuthClient(): Auth {
  const auth = getAuth(getFirebaseApp());
  if (!authTestModeConfigured && typeof window !== 'undefined') {
    authTestModeConfigured = true;
    if (process.env.NEXT_PUBLIC_FIREBASE_PHONE_TEST_MODE === 'true') {
      auth.settings.appVerificationDisabledForTesting = true;
    }
  }
  return auth;
}

export function getDbClient(): Firestore {
  return getFirestore(getFirebaseApp());
}

let rtdbSingleton: Database | undefined;
export function getRtdbClient(): Database {
  if (!rtdbSingleton) rtdbSingleton = getDatabase(getFirebaseApp());
  return rtdbSingleton;
}

let functionsSingleton: Functions | undefined;

export function getFunctionsClient(): Functions {
  if (!functionsSingleton) {
    functionsSingleton = getFunctions(getFirebaseApp(), region);
    if (process.env.NEXT_PUBLIC_USE_FUNCTIONS_EMULATOR === 'true') {
      connectFunctionsEmulator(functionsSingleton, 'localhost', 5001);
    }
  }
  return functionsSingleton;
}
