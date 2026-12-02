# Roadmap

Where `service/` and `console/` stand and the work that remains, in order. Mark each task with
`[x]` when it is done.

## Current status

| Area             | Service                                                                                                                                                             | Console                                                                   |
|------------------|---------------------------------------------------------------------------------------------------------------------------------------------------------------------|---------------------------------------------------------------------------|
| Buckets          | List, create, edit, delete, empty, details with statistics (description and color in SQLite)                                                                        | All of the above, in the *Buckets* section                                |
| Objects          | List (prefix/delimiter, paging, search, filters and sort of a folder), upload, multipart, download, copy, delete one or many, zip download, folders, presigned URLs | All of the above, with preview, drag & drop and a transfer queue          |
| Anonymous access | Rules per prefix or pattern (`readOnly`, `writeOnly`, `readWrite`), applied by `AnonymousAccessFilter`                                                              | Create and delete rules per bucket                                        |
| Auth             | JWT + SigV4, the root key from the env plus access keys per bucket, login and general rate limits                                                                   | Login, *Access keys* section                                              |
| Operations       | Health check, structured logs, OpenAPI, Docker image, CI                                                                                                            | Docker image on nginx; `docker-compose.yml` for both                      |
| Statistics       | Counters in memory, a history table by minute and hour for the total and each bucket, recent activity                                                               | The *Overview* section: now, the history of a range, activity and storage |

## Assessment

From 1 to 10, as a lightweight self-hosted S3 storage (2026-10-31, `1.0.0`):

| Area                  |  Score  | Why                                                                                                               |
|-----------------------|:-------:|-------------------------------------------------------------------------------------------------------------------|
| S3 compatibility      |  **9**  | AWS CLI and rclone pass everything; Mint only fails on what is out of scope                                       |
| Security              | **8.5** | SigV4 hardened, encrypted keys, rate limits, internal audit fixed. Missing: its own TLS and an external one       |
| Tests                 | **8.5** | ~550 service tests, ~150 console tests and real clients, all in CI except Mint                                    |
| Architecture and code |  **8**  | Clear layers and features; `ObjectService` is still big                                                           |
| Performance           | **7.5** | Light on memory, fast small uploads and listings; reads, big or parallel uploads and ListBuckets lag behind MinIO |
| Production readiness  |  **6**  | Small image, logs, health check, backups. Missing: metrics, long-running use                                      |

Overall **8**; within its scope it can reach **8.5–9**.

## Done (up to 1.0.0)

- **S3 API** complete for its scope (objects, folders, ListObjects V1/V2, multipart, presigned
  URLs, `aws-chunked`, `501` for the rest), verified with the AWS CLI, rclone and MinIO Mint.
- **Access**: SigV4 and JWT, access keys per bucket, anonymous rules, rate limits.
- **Admin API** with Problem Details in English and Spanish and OpenAPI; **console** with browser,
  transfer queue, *Buckets* and *Access keys* sections, texts in slang YAML like the service, and
  a login with the brand over the dot grid.
- **Operations**: metadata in SQLite (WAL), benchmarks, health check, structured logs, Docker
  images, `docker-compose.yml`, CI, a Railway template, Winter `1.0.0`.
- **Release**: open source docs and license, visual identity and icon, the social preview on
  GitHub, the security and code audit of 2026-10-21 fixed.

## **1** Next

- [ ] **1.1** Rename and move folders (all their content has to be copied and deleted, and it must
  be decided what happens if it fails halfway).
- [ ] **1.2** A higher general rate limit (or none) for signed requests: one machine with many
  parallel workers gets `SlowDown` above 2000 requests/min.
- [ ] **1.3** Search a whole bucket, its subfolders included (today the search looks at the open
  folder only).
- [x] **1.4** An *Overview* section in the console: what the service is doing now and what it did
  in the last hour, 24 hours, 7 or 30 days, for every bucket or for one. Its design is in
  the *Screens* page of the canvas.
    - [x] **1.4.1** Counters in memory (`StatsService`), fed by a global filter (requests, statuses,
      uploads and downloads in progress) and by the streams of the objects (bytes in and out): the
      last 5 minutes in slots of 2 s, for the total and for each bucket with traffic.
    - [x] **1.4.2** History in one table: a row per minute kept 24 hours and a row per hour kept 30
      days, for the total and for each bucket (uploads, bytes in, downloads, bytes out, deletes,
      requests, errors). Written every 10 s in one transaction, never inside a request; a period
      without activity has no row; deleting a bucket deletes its rows; `storage-cleanup` deletes the
      old ones.
    - [x] **1.4.3** Recent activity: the last 100 changes that ended well (upload, copy, delete,
      folder deleted, bucket created, deleted or emptied; a multi-delete is one entry), with the
      bucket, the key, the size and who did it. In memory only, lost on a restart; reads and errors
      stay out.
    - [x] **1.4.4** `GET /{admin}/stats?bucket=` (the counters of now, the uploads in progress, the
      recent activity and the service: version, uptime, memory, database size), answered from
      memory, and `GET /{admin}/stats/history?range=&bucket=` (the points of the chart, the totals
      of the range and the storage: objects, size, biggest buckets, pending multipart uploads), from
      the database. Neither they nor the health check count as requests or are logged.
    - [x] **1.4.5** The console feature `overview` (`/?bucket=&range=`, the home and the first section of
      the rail): it polls the first endpoint every 2 s and the second when it opens, when the range
      or the bucket changes and once a minute; the polling stops while the tab is hidden. Charts with
      `CustomPaint`, no new dependency.
    - [x] **1.4.6** The warp benchmark before and after (three runs of each image, one after the
      other): uploads, HEAD and the mixed load don't change; a GET of 1 KiB loses ~3.6%, one of 1 MiB
      ~2% and one of 16 MiB ~0.5% (`DECISIONS.md` §12).
- [ ] **1.5** In the 3 points of bucket or a tab in bucket settings, add the option to export the
  entire bucket, like a manual backup.
- [ ] **1.6** Events pushed by the service (Server-Sent Events, which Winter has), so the browser
  refreshes by itself when another client changes the open folder. Only if the polling of 1.4
  falls short: a browser's `EventSource` can't send `Authorization`, so it needs the token in the
  URL or a ticket.

## Parked

- Console light theme.
- Bucket policies, MD5/checksum validation and advanced multipart cases.
- S3 compatibility that is out of scope (it shows up in Mint): SigV2 signatures (including
  `s3 presign` from CLI v1), validating `x-amz-content-sha256` and the `aws-chunked` checksums,
  POST policy uploads, versioning and tags (only answered as none), notifications, S3 Select,
  retention/object lock and MinIO's own APIs (admin, snowball, force-delete).
- Big uploads from many clients faster than ~150–185 MiB/s in total (MinIO: 440–730 with 8 clients of
  16 MiB). Measured: the service serves every request from one isolate and keeps one core busy,
  using ~1.25 of 12. Without the md5 it reaches ~235 MiB/s, so computing it in other isolates gives
  half more at most; beyond that, requests would have to be served by several isolates (the
  database, the queues by key and the rows in memory shared). Not worth it for a light storage:
  it is already more than a 1 Gbit/s network carries (`service/tool/benchmark/RESULTS.md`, *What
  would improve it*).
- Keys with characters the filesystem doesn't support (`<>:"|?*` on Windows): keys would have to be
  encoded on disk.

## Ideas

- An endpoint that returns the whole tree of files of a bucket as JSON.
- Backups started by hand (from the console or the admin API).
- Reconcile a bucket by hand (an admin endpoint and a button in the console), instead of restarting
  the service after changing files in the volume.
