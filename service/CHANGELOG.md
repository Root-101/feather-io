# Changelog

## 1.4.1 (2026-12-26)

- Winter `1.1.0`. No change to the endpoints; what now answers differently:
  - A query that isn't valid percent-encoded UTF-8 (`?prefix=%ff`) is a `400` (it was a `500`).
  - An HTTP/1.1 request without `Host` is a `400`.
  - A JSON body with a `Content-Encoding`, or in a charset the service can't decode, is a `415`.
    Uploads keep accepting any `Content-Encoding`, which is stored with the object.
  - A path that starts with `//` is no longer read as if its first segment were a host.
- A client that leaves in the middle of an upload is no longer logged as an unhandled error, and a
  download that fails while it is sent is logged as an error (it was only seen with
  `LOG_LEVEL=debug`).

## 1.4.0 (2026-12-01)

- Statistics for the console's *Overview*. `StatsFilter`, the first global filter, counts every
  request (its status, the bytes of an upload and of a download while their bodies go by, what is
  in progress and the change it made to the storage), for the total and for its bucket; a request
  only adds to counters in memory.
- `GET /{admin}/stats?bucket=` (permission `admin.stats.get`), answered from memory: the last 5
  minutes in slots of 2 seconds (requests, bytes in and out, errors), the uploads and downloads in
  progress, the last 20 changes of the storage and the service (version, uptime, memory, size of
  the database). A multipart upload is one upload in progress from its first part until it is
  completed or aborted, or until 10 seconds go by without a part.
- `GET /{admin}/stats/history?range=1h|24h|7d|30d&bucket=` (permission `admin.stats.history`), from
  the database: the points of the chart (60 of a minute, 96 of 15 minutes, 168 of an hour or 120 of
  6 hours), the totals of the range and the storage (objects, size, the biggest buckets, pending
  multipart uploads). An unknown range is `400 stats.invalidRange`.
- A new `stats` table (schema version 3, migrated when the service starts): a row per minute kept
  25 hours and a row per hour kept 31 days, for the total and for each bucket that exists, written
  by the `stats-flush` task every 10 seconds, never inside a request. A period without activity has
  no row, deleting a bucket deletes its rows and `storage-cleanup` deletes the old ones.
- The recent activity is the last 100 changes that ended well (upload, copy, delete, folder
  deleted, bucket created, deleted or emptied; a multi-delete is one entry), with the bucket, the
  key, the size and who made it (the console, the root key, an access key or an anonymous rule).
  It lives in memory and starts over with the service; reads and errors are not in it.
- Neither the two statistics requests nor the health check are counted as requests or written to
  the log.
- Counting costs a download about 2–4% with 8 clients (GET of 1 KiB -3.6%, of 1 MiB -2%, of 16 MiB
  -0.5%); uploads, HEAD and the mixed load don't change.
- `LOG_REQUESTS` (default `true`): `false` leaves out the two lines per request (`REQUEST: …`,
  `RESPONSE: …`). The Docker image sets it to `false`, so a deployment logs changes of state,
  warnings and errors only; `-e LOG_REQUESTS=true` brings the lines back.
- `FeatherIO.version` is the version of the service, shown by the *Overview*.

## 1.3.0 (2026-12-01)

- Buckets have a manual order, a new `position` in the `bucket` table: `PUT /{admin}/bucket-order`
  with `{"buckets": [...]}` (permission `admin.bucket.order`) saves it, first to last; buckets left
  out go after them and names that are not buckets are ignored. A new bucket goes last.
- ListBuckets (`GET /`) answers in that order, on the JSON and the S3 XML (it was the order of the
  folders on disk), and takes `?sort=position|name|objects|size|created_at&order=asc|desc` (ties by
  name; anything else is `400 InvalidArgument`).
- The list of buckets comes from the `bucket` table; a folder created by hand in the volume gets
  its row (last in the order) the next time the buckets are listed.
- The objects, size and last modification of a bucket (ListBuckets and `GET /{admin}/bucket/{bucket}`)
  come from the `object_meta` table instead of walking every object, and `?sort=objects|size` is
  sorted by the database. Folders created with a marker have a row there too, and don't count.
- The `storage-cleanup` task (at start and once a day) reconciles `object_meta` with the volume
  and logs it: a line per bucket (`Bucket reconciled`: files, added, updated, removed, skipped,
  errors, ms), a warning per file it couldn't read and a total. A file copied, changed or deleted
  by hand counts after it; its ETag is computed on the first read. Rows of a bucket that couldn't
  be read whole are never deleted.
- ListObjects (V1 and V2) reads `object_meta` instead of walking the folder of the prefix: a page
  is a query from the last key of the previous one, and size, date and ETag come from the row. A
  file copied into the volume by hand is listed after the reconciliation; one deleted by hand is
  listed until then, or until a `GET` of it answers `404`.
- Keys are sorted by code point (S3's order) instead of by UTF-16 units: it only differs for
  characters outside the BMP, such as emojis.
- `total_keys` is only counted for the JSON listing.
- ListObjects takes the console's query of a folder:
  `?search=&type=&size=&date=&sort=name|size|modified&order=asc|desc&offset=`. With any of them it
  answers the level of the prefix (objects and folders, folders first) searched by name, filtered
  and sorted, paged by `offset` + `max-keys`, with `total_keys` and no continuation token. Any
  filter leaves the folders out, the type goes by the extension of the name, and an unknown value
  is `400 InvalidArgument`. S3 clients never send them, and an access key or an anonymous rule
  searches only what it can already list.
- Reads are faster (GET of 1 KiB +24%, HEAD +31% with 8 clients): the rows of the 10 000 objects
  read last are kept in memory, dropped by every write of them, and a GET or HEAD looks at the file
  once instead of twice.
- An upload is written to disk in blocks of 256 KiB, each hashed (md5) while the disk writes it,
  instead of a write and a hash per piece received: about 10% faster with one client, the same with
  8 (`tool/benchmark/profile_put.dart` times the steps of a big PUT).
- First schema migration (version 2): a volume of 1.2.0 or older is migrated when the service
  starts, and its buckets keep the alphabetical order. Migrations are written with Drift's
  `make-migrations`: a snapshot of every schema in `drift_schemas/` and tests that migrate each old
  version.
- The validation message of a repeated bucket is `errors.validations.repeatedBucket` (it was
  `accessKeyRepeatedBucket`), shared by access keys and the bucket order.

## 1.2.0 (2026-11-24)

- Dart 3.14 (image `dart:3.14.0`) and every dependency on its latest version, pinned exactly.
- Errors of the admin API that only it can raise are now `<feature>.<rule>` codes instead of
  made-up S3 codes: `InvalidCredentials` -> `auth.invalidCredentials` (403), `NoSuchAccessKey` ->
  `accessKeys.notFound` (404), the login lock -> `auth.tooManyLoginAttempts` (429, `Retry-After`)
  and a delete of a folder without `prefix` -> `buckets.missingFolderPrefix` (400). Anything about
  buckets and objects keeps its S3 code on both APIs.
- `POST /{admin}/login`: `expire_at` is an ISO 8601 date in UTC like every other date of the API
  (it was epoch milliseconds); a missing `access` or `secret` is a `422` with `violations` (it was a
  `400`).
- Unexpected errors of the login and of the zip download are a `500` with the request id, logged
  with their stack trace (they were a `400` without a trace).
- Internal, following the Winter service standard: `lib/db/` with a table per file, `core/`, every
  repo, service and controller in Winter's DI (one instance each), permissions in one place
  (`security/permissions.dart`), the login in `AuthService`, one constant-time comparison for
  secrets and signatures, `utcNow()`/`toJsonDate()` for dates, and the tests in memory
  (`WinterTestClient`) with a scan of every route and of every error code.

## 1.1.1 (2026-11-06)

- No changes; released with the fix of the console.

## 1.1.0 (2026-11-06)

- The server listens on `::` (every interface, IPv4 and IPv6) instead of `0.0.0.0` (IPv4 only).
  Railway's private network reaches services over IPv6, so `http://<service>.railway.internal:8080`
  was refused (`Connection refused`) while the public URL worked.
- New optional variable `HOST`, the address to listen on (`0.0.0.0` on a host without IPv6).
- The image is published on each release (`v*.*.*` tag, `.github/workflows/release.yml`, after the
  CI) as `ghcr.io/root-101/feather-io:<version>`, for amd64 and arm64; `latest` is the last
  stable one. `docker-compose.yml` runs the published images.

## 1.0.2 (2026-10-31)

- No changes; released with the new changelog at the root of the repository.

## 1.0.1 (2026-10-31)

- Two uploads of the same key at once (PutObject, CopyObject or CompleteMultipartUpload) could
  leave the content of one with the headers (`Content-Type`, `x-amz-meta-*`…) of the other: moving
  the file into place and saving its metadata now happen together, one upload of a key after the
  other.

## 1.0.0 (2026-10-31)

The first stable version, after seven release candidates: the S3 API within its scope (objects,
folders, ListObjects V1/V2, multipart, presigned URLs, `aws-chunked`), SigV4 and JWT, access keys
per bucket, anonymous rules, rate limits, the admin API with OpenAPI, metadata in SQLite, health
check, structured logs and a 24 MB Docker image. AWS CLI 34/34, rclone 19/19 and MinIO Mint without
failures in scope (`service/tool/s3_compat/RESULTS.md`); benchmarks in
`service/tool/benchmark/RESULTS.md`.

- Winter `1.0.0`, its first stable version. Its API changed names before 1.0: an optional variable
  is `env.tryFind` (`find` now fails when it is missing, like `di.find`) and `AuthFilter` takes
  `rule:` instead of `rules:`.

## 1.0.0-rc.7 (2026-10-25)

- Winter `1.0.0-rc.6`. The route table logged at start-up was a single line full of `\n` and
  `\x1b` escapes; now it is one line per route (method, path, key and filters) between the
  `Routes log start` and `Routes log end` lines. `S3BucketNameFilter` shows its name there.

## 1.0.0-rc.6 (2026-10-22)

Fixes from a security audit and a code audit.

- Winter `1.0.0-rc.5`. The admin API only reads a JSON body with a JSON `Content-Type`
  (`application/json`): a body sent as `text/plain` or without `Content-Type` is now a `415`, so a
  page of another site can't post it without a CORS preflight. The console already sends it.
- Admin API responses carry `Cache-Control: private`; S3 responses still carry only the
  `Cache-Control` stored with the object, as in S3.
- Security:
  - SigV4 rejects a request with an `x-amz-*` header that is not signed (`AccessDenied`), as S3
    does: a presigned PUT URL plus an unsigned `x-amz-copy-source` copied any object the signer
    could read. `x-amz-content-sha256` and the ACL headers (ignored) may stay unsigned.
  - The login lock is checked again once the body is read: requests that held back their bodies
    each got a guess past it.
  - An anonymous rule with `*` only opens a listing if it ends in `*` (`photos/*.jpg` listed
    `photos/a.jpg.zip` through the prefix `photos/a.jpg`), and object routes match the rule
    against the key with its trailing `/` (a write rule no longer creates or deletes folders it
    doesn't cover).
  - HTML, SVG and XML objects are sent with `Content-Security-Policy: sandbox`.
  - A bucket created again doesn't inherit the access key grants and anonymous rules left with its
    name.
  - A warning at start-up when `FEATHER_SECRET` has fewer than 16 characters, or `JWT_SECRET` or
    `KEYS_ENCRYPTION_SECRET` fewer than 32 (it still starts).
  - The XML parser accepts at most 64 nested elements (a deeper body is `MalformedXML`, not a
    stack overflow).
- Keys: `..` inside a name is allowed (`report..final.pdf`); a `..`, `.` or empty segment
  (`a//b`, `a/./b`) is `InvalidArgument`, and on Windows so is a name ending in a dot or a space.
- A key and a folder with the same name (`docs/readme` when `docs` is an object, or `docs` when
  `docs/` holds objects) answer `409 KeyConflict` instead of 500, without leaving the temp file.
- Two `CompleteMultipartUpload` of the same upload at once (a client that retries) answer the same
  instead of corrupting the object, and a part uploaded twice at once keeps its file and ETag
  together.
- Two PUTs of the same key at once can no longer leave an ETag and headers that don't match the
  content.
- CopyObject keeps the trailing `/` of the target key, so a copy to a folder is rejected.
- Once a day (and at start-up) the service deletes the temp files of `.tmp/` older than a day and
  aborts the multipart uploads started more than 7 days ago.
- Deleting a folder whose name has an emoji deletes the metadata of its objects.
- `pubspec.lock` is committed; the Docker image resolves with `--enforce-lockfile`.

## 1.0.0-rc.5 (2026-10-19)

- Winter `1.0.0-rc.3`. JSON errors carry the `instance` (the path of the request) of RFC 9457, and
  `422` is titled `Unprocessable Content` (RFC 9110).
- The rate limit headers follow the IETF draft: `RateLimit-Policy` and `RateLimit` replace
  `X-RateLimit-*`.
- `GET /{admin}/health` answers `application/health+json`: `"status": "pass"`/`"fail"`, with a list
  per check (it was `UP`/`DOWN`). Update the probes that read the body; the status codes don't change.
- GetObject honours the conditional headers: `If-None-Match`/`If-Modified-Since` give `304`, a
  failed `If-Match`/`If-Unmodified-Since` gives `412 PreconditionFailed`.
- `TRUSTED_PROXIES` also takes the public scheme of the request from `X-Forwarded-Proto` (presigned
  URLs without `PUBLIC_URL`), and an IPv6 client counts by its /64 in the rate limits.

## 1.0.0-rc.4 (2026-10-15)

- No changes; released with the console's fix of the SVG preview.

## 1.0.0-rc.3 (2026-10-13)

- No changes; released with the console's fix of the `Content-Type` of uploads.

## 1.0.0-rc.2 (2026-10-11)

- The Docker image no longer declares a `VOLUME`: platforms that mount their own (Railway)
  reject it. Mount one at `/data` (`STORAGE_VOLUME_PATH`) as before.

## 1.0.0-rc.1 (2026-10-10)

First release candidate of the S3-compatible service.

- **S3 API**: buckets (create, list, delete, location), objects (upload streamed to disk, download
  with `Range`, `HEAD`, copy with conditions, delete one or up to 1000, folders, stored headers and
  storage class, real ETags), ListObjects V1 and V2 (prefix, delimiter, paging,
  `encoding-type=url`) and multipart (create, parts, copy of parts, complete, abort, list parts and
  uploads). XML like S3 by default, JSON with `Accept: application/json`; unimplemented
  subresources answer `501 NotImplemented`.
- **Authentication**: AWS SigV4 in the header and in presigned URLs (up to 7 days), `aws-chunked`
  bodies, clock skew and body sha256 checks; JWT for the console.
- **Access**: managed access keys (read, write or both, per bucket or on every bucket, expiry,
  secrets encrypted with AES-256-GCM) and anonymous access rules per prefix or pattern.
- **Admin API** for the console: bucket details and statistics, empty a bucket, delete a folder,
  presigned links, zip downloads, anonymous rules and access keys; documented with OpenAPI and
  Swagger UI.
- **Operations**: health check at `/{admin}/health`, structured logs (`LOG_FORMAT=json`), a rate
  limit per IP and login throttling, error messages in English and Spanish, metadata in SQLite (WAL)
  inside the storage volume, and a 24 MB Docker image.
- Tested against the AWS CLI v2, rclone and the 15 suites of MinIO Mint.
