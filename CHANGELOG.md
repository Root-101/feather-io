# Changelog

What changed in each version of Feather IO, in broad strokes. The service and the console are
released together with the same version; the details of each are in their own changelogs:
[`service/CHANGELOG.md`](service/CHANGELOG.md) and [`console/CHANGELOG.md`](console/CHANGELOG.md).

## 1.4.1 (2026-12-26)

- Service: Winter `1.1.0`, with the fixes of its full review. A request with a badly encoded query
  or a client that leaves in the middle of an upload is no longer reported as a server error.
- Console: no changes.

## 1.4.0 (2026-12-01)

- A new *Overview* section, where the console now opens: what the service is doing (uploads and
  downloads in progress, what comes in, goes out and is asked, refreshed every 2 seconds), what it
  did in the last hour, 24 hours, 7 or 30 days with a chart, the recent changes of the storage with
  who made them, what is stored and the state of the service; for every bucket or for one.
- Service: it counts its traffic in memory and keeps its history in the database (a row per minute
  for a day and per hour for a month), served by two new endpoints of the admin API. The database
  gets a migration (a new table); a volume of an older version is migrated when the service starts.
  Back it up before upgrading.
- Service: the Docker image no longer writes two log lines per request (`LOG_REQUESTS=true` brings
  them back).
- Console: an address that doesn't exist shows its own page with a way back, instead of the
  router's default one, whose button led nowhere.

## 1.3.0 (2026-12-01)

- Buckets have a manual order: dragged in the console's *Buckets* section, it is the order of the
  bucket list everywhere. The browser's bucket table sorts by any column (name, objects, size,
  created) with a click on its header, and the sort goes in the URL.
- Service: the database gets its first migration (the order of the buckets); a volume of an older
  version is migrated when the service starts, keeping its data. Back it up before upgrading.
- Service: the bucket list no longer walks every object; the objects and size of each bucket come
  from the database, which is compared with the volume when the service starts and once a day.
  Files changed in the volume by hand count after that.
- Service: listing objects reads the database too, so a page costs the same whatever its folder
  holds. Keys are sorted by code point, as in S3.
- Service: reading small objects is about a quarter faster, and an upload from a single client
  about a tenth.
- Browser: the search and the filters look at the whole folder, not only at the pages already
  loaded, and the object list sorts by name, size or date with a click on its header. The service
  does it, and the search, the filters and the order go in the URL.

## 1.2.0 (2026-11-24)

- Flutter 3.50.1 / Dart 3.14 and every dependency on its latest version, in development and in the
  images.
- Service: follows the Winter service standard (as Dumpling). Admin API clients may notice it: the
  errors only the admin API raises have codes `<feature>.<rule>` (`auth.invalidCredentials`,
  `auth.tooManyLoginAttempts`, `accessKeys.notFound`, `buckets.missingFolderPrefix`), the login's
  `expire_at` is an ISO 8601 date and a login without a field is a `422`. The S3 API doesn't change.
- Console: the rail opens and closes with a notch on its edge, under the Feather IO icon (and its
  name when it is open); errors show in the chosen language; if the console can't start it says so
  with a way to retry, instead of staying on the splash.

## 1.1.1 (2026-11-06)

- Console: the success notices of renaming, moving, creating a bucket, an anonymous rule or an
  access key show again (they failed in the published build).

## 1.1.0 (2026-11-06)

- Service: listens on IPv4 and IPv6 (`::`) by default, so it can be reached over private networks
  that are IPv6 only, such as Railway's; `HOST` changes it.
- Console: shows the browser's language (Spanish or English) until the user picks one, the splash
  included.
- Both images are published on each release, for amd64 and arm64:
  `ghcr.io/root-101/feather-io` and `ghcr.io/root-101/feather-io-console`. `docker-compose.yml`
  uses them, so it no longer builds anything.

## 1.0.2 (2026-10-31)

- This changelog: the general changes of each version, with the details in the changelogs of
  the service and the console.

## 1.0.1 (2026-10-31)

- Service: two uploads of the same key at once could leave the content of one with the headers of
  the other.

## 1.0.0 (2026-10-31)

The first stable version, after seven release candidates, on Winter `1.0.0`.

- Service: the S3 API within its scope, SigV4 and JWT, access keys per bucket, anonymous rules,
  rate limits, the admin API with OpenAPI and a 24 MB Docker image. AWS CLI, rclone and MinIO Mint
  pass without failures in scope.
- Console: object tables behave like links (hand cursor, the name underlined, a click opens an
  object's details), a right click opens the menu of a bucket or object, and text is no longer
  selectable.

## 1.0.0-rc.7 (2026-10-25)

- Service: Winter `1.0.0-rc.6`, with a readable route table in the start-up log.
- Console: new login screen, the splash of `index.html`, and texts as slang YAML files like the
  service's.

## 1.0.0-rc.6 (2026-10-22)

Fixes from a security audit and a code audit.

- Service: unsigned `x-amz-*` headers are rejected, the admin API only reads JSON bodies sent as
  JSON, HTML/SVG/XML objects are sandboxed, tighter anonymous rules and login lock, `409 KeyConflict`
  for a key and a folder with the same name, safer parallel uploads and multipart completes, and a
  daily cleanup of temp files and stale multipart uploads.
- Console: previews never run uploaded pages, nginx sends a Content-Security-Policy and other
  security headers, and keys with `#` or `%` are encoded in the URLs.
- Both: `pubspec.lock` is committed and the Docker images resolve with `--enforce-lockfile`.

## 1.0.0-rc.5 (2026-10-19)

- Service: Winter `1.0.0-rc.3`, the IETF `RateLimit` headers, a health check in
  `application/health+json` (update probes that read its body), conditional GETs (`304`/`412`),
  and `X-Forwarded-Proto` from trusted proxies.

## 1.0.0-rc.4 (2026-10-15)

- Console: the details of an SVG object show its preview.

## 1.0.0-rc.3 (2026-10-13)

- Console: uploads send the `Content-Type` of the file's extension instead of `application/json`.

## 1.0.0-rc.2 (2026-10-11)

- Service: the Docker image no longer declares a `VOLUME` (Railway rejects it).
- Console: `GET /health` in nginx for the orchestrator.

## 1.0.0-rc.1 (2026-10-10)

First release candidate.

- Service: the S3-compatible API (buckets, objects, folders, ListObjects V1/V2, multipart,
  presigned URLs), SigV4 and JWT, access keys, anonymous rules, the admin API, health check,
  structured logs and a Docker image.
- Console: the object browser with a background transfer queue, the *Buckets* and *Access keys*
  sections, English and Spanish, and a Docker image on nginx.
