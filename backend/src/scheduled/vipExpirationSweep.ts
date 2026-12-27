import { expireStaleVipUsers } from '../services/loyalty';

export async function vipExpirationSweepHandler(): Promise<void> {
  try {
    const count = await expireStaleVipUsers();
    if (count > 0) {
      console.log('vipExpirationSweep: expired VIP for', count, 'user(s)');
    }
  } catch (e) {
    console.error('vipExpirationSweep: error', e);
  }
}
