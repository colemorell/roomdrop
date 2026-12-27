import { orderTimeoutSweepHandler } from './orderTimeoutSweep';
import { releaseRunnerPendingSweepHandler } from './releaseRunnerPendingSweep';
import { engagementCampaignSweepHandler } from './engagementCampaignSweep';
import { ratingReminderSweepHandler } from './ratingReminderSweep';
import { interceptedDropCheckSweepHandler } from './interceptedDropCheckSweep';
import { tipWindowSweepHandler } from '../services/tipWindow';

const SWEEPS: ReadonlyArray<[name: string, run: () => Promise<void>]> = [
  ['tipWindow', tipWindowSweepHandler],
  ['orderTimeout', orderTimeoutSweepHandler],
  ['releaseRunnerPending', releaseRunnerPendingSweepHandler],
  ['engagementCampaign', engagementCampaignSweepHandler],
  ['ratingReminder', ratingReminderSweepHandler],
  ['interceptedDropCheck', interceptedDropCheckSweepHandler],
];

export async function masterSweepHandler(): Promise<void> {
  for (const [name, run] of SWEEPS) {
    try {
      await run();
    } catch (e) {
      console.error(`masterSweep: ${name} failed`, e);
    }
  }
}
