# Cloud Run CPU quota incident

**April 14, 2026.** After a full backend deploy, sign-up and other calls began failing with 503 and 429 errors. The functions' own logs showed nothing, because the requests never reached them.

## Cause

Second-generation Firebase Functions each run as a separate Cloud Run service. RoomDrop had about 70, with a default of one CPU per instance. Together they reached the regional limit of 20 CPUs, so Cloud Run refused to start more instances.

A second limit made recovery slower. Deploying every function at once exceeded the number of changes allowed per minute, which left some functions on the old version.

## Why it was hard to spot

The apps showed generic errors on unrelated screens, which looked like several separate bugs. The cause was only visible in the Cloud Run request logs, where the failures mentioned `cpu_allocation`.

## What changed

- **Less CPU per function.** Most functions moved to half a CPU. Checkout and other calls where speed matters kept a full one.
- **Fewer scheduled jobs.** Jobs that ran every minute or so were combined into `masterSweep`, taking the total from seven to four.
- **Smaller deploys.** Functions were deployed in batches to stay under the limit.

A quota increase was requested the same day.

## Trade-offs

A function with less than one CPU handles one request per instance, so a burst of traffic starts more instances. That suited many functions with light traffic, but would not suit a few busy ones.

Combining jobs also means one can affect the others. `masterSweep` now catches errors from each job so the rest still run.

## Lessons

- Count services, not only traffic. Many quiet functions can use up a regional quota.
- When a function fails without logging anything, check the platform's request logs.
- Set CPU limits on purpose instead of accepting the default.
