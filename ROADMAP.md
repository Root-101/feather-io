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

| Area                  |  Score  | Why                                                                                                                             |
|-----------------------|:-------:|---------------------------------------------------------------------------------------------------------------------------------|
| S3 compatibility      |  **9**  | AWS CLI and rclone pass everything; Mint only fails on what is out of scope                                                     |
| Security              | **8.5** | SigV4 hardened, encrypted keys, rate limits, internal audit fixed. Missing: its own TLS and an external one                     |
| Tests                 | **8.5** | ~670 service tests, ~225 console tests and real clients, all in CI except Mint                                                  |
| Architecture and code |  **8**  | Clear layers and features; `ObjectService` is still big                                                                         |
| Performance           | **7.5** | Light on memory, fast small uploads and listings; reads, big or parallel uploads and ListBuckets lag behind MinIO               |
| Production readiness  |  **6**  | Small image, logs, health check, backups, statistics in the console. Missing: metrics for a monitoring system, long-running use |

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
- [ ] **1.4** In the 3 points of bucket or a tab in bucket settings, add the option to export the
  entire bucket, like a manual backup.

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
- Events pushed by the service (Server-Sent Events, which Winter has), so the browser
  refreshes by itself when another client changes the open folder. Only if the polling of overview
  falls short: a browser's `EventSource` can't send `Authorization`, so it needs the token in the
  URL or a ticket.
