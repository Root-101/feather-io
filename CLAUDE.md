# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this
repository. It is the single source of truth for project rules.

## Overview

Monorepo for a lightweight S3-compatible storage system:

- `service/` — Dart backend built on **Winter** `1.0.0` (from pub.dev; its source is also at
  `../winter`, a sibling of this repo). Its guides (`doc/`), examples (`example/`, the apps
  `auth_jwt` and `production` are the closest to this service) and `DECISIONS.md` are the
  reference; read its source when an API is unclear.
- `console/` — Flutter Web admin console. Talks to the service over REST.

The two packages are strictly decoupled: they share nothing but the HTTP contract.

Scope relaxations still in force: focus on core S3 CRUD. Ignore bucket policies, MD5/checksum
validation and advanced multipart edge cases for now.

`DECISIONS.md` explains the non-obvious design decisions (rate limits and their numbers, SigV4,
anonymous access…) with the data behind them; update it when one of them changes.

`ROADMAP.md` lists the pending work in order, as checkboxes. When a change completes a roadmap task,
mark it `[x]` in the same change; add new pending work to the right section.

Each release adds its version to three changelogs: `CHANGELOG.md` at the root (the general changes,
one or two lines per package) and `service/CHANGELOG.md` / `console/CHANGELOG.md` (the details).

Releasing a version `X.Y.Z`:

1. A `[release] X.Y.Z: …` commit: the version in both `pubspec.yaml` and in `FeatherIO.version`
   (the *Overview* shows it; a test compares it with the pubspec), the status line of
   `README.md`, `SECURITY.md`, the image tags in `docker-compose.yml` and in the `docker run`
   examples of the READMEs and `docs/console.md`, and the three changelogs.
2. Merge the branch into `develop` (`Merge <branch> into develop`), then `develop` into `main`
   (`Merge develop into main: X.Y.Z`), both `--no-ff`.
3. Push `develop`, `main` and the tag `vX.Y.Z` (on the merge of `main`) one right after the other:
   the README of `main` names images that only exist once the tag is built.
4. `.github/workflows/release.yml` runs the CI and publishes `ghcr.io/root-101/feather-io:X.Y.Z`
   and `ghcr.io/root-101/feather-io-console:X.Y.Z` (amd64 and arm64); `latest` only moves for
   versions without `-rc`, so a `vX.Y.Z-rc.N` tag tries the workflow. Then pull the images logged
   out and run the compose from an empty folder.

Tables in Markdown files are aligned the way the IDE formats them: every column padded to its widest
cell, and the separator row with dashes across the whole width (`|------|`), never `|---|---|`.
`python service/tool/md_tables.py FILE…` aligns them, and both `report.py` write `RESULTS.md` so.

## Commands

The project pins Flutter via FVM (`.fvmrc` in both packages, Flutter 3.50.1 / Dart 3.14). Both
packages need Dart SDK ^3.14.0. The system `dart` on PATH may be older, so prefix commands with
`fvm` (`fvm dart …`, `fvm flutter …`).

### Service (run from `service/`)

Relative paths in the env (`STORAGE_VOLUME_PATH=./uploads_local`) resolve against the working
directory, so always run from `service/`.

```bash
fvm dart pub get
fvm dart run build_runner build          # only for Drift (lib/db/database.g.dart)
fvm dart run drift_dev make-migrations   # after bumping schemaVersion (see Storage)
fvm dart run slang                       # after editing lib/i18n/*.i18n.yaml (error messages)
fvm dart analyze
fvm dart test                            # all tests
fvm dart test test/features/s3/objects/put_object_test.dart  # one file
fvm dart test test/features/s3/objects/put_object_test.dart --plain-name "Should upload successfully in root"
```

Run the server (port 8080) with the env from `.vscode/launch.json`:

```bash
FEATHER_ACCESS=access FEATHER_SECRET=secret JWT_SECRET=some-jwt-secret \
KEYS_ENCRYPTION_SECRET=some-keys-secret STORAGE_VOLUME_PATH=./uploads_local ADMIN_PREFIX=_admin \
fvm dart run lib/main.dart
```

Required env (`requiredEnvVariables`, checked at once with `env.requireAll` before anything
starts): `FEATHER_ACCESS`, `FEATHER_SECRET`, `JWT_SECRET`, `KEYS_ENCRYPTION_SECRET`,
`STORAGE_VOLUME_PATH`. Optional: `ADMIN_PREFIX` (default `_admin`), `RESERVED_BUCKET_NAMES`,
`MAX_OBJECT_SIZE` (bytes, default 5 GiB), `HOST` (default `::`, IPv4 and IPv6: Railway's private
network only reaches it over IPv6), `LOG_FORMAT` (`json` for one JSON object per line,
otherwise readable lines), `LOG_LEVEL` (`debug`, `info` (default), `warning`, `error`) and
`LOG_REQUESTS` (the two lines per request; `true` by default, `false` in the Docker image).
`main()` reads `.env`/`.env.<WINTER_PROFILE>` under the process variables (`Env.load()`), so a
local `.env` works too. See `service/README.md` (its endpoint table lists only some routes, so treat the
controllers as the source of truth).

`service/Dockerfile` builds with `docker build -t feather-io .` from `service/` (each release
publishes it as `ghcr.io/root-101/feather-io`). It compiles AOT on `dart:3.14.0` with `dart build cli` (the build hook of the `sqlite3`
package bundles SQLite next to the binary, so no system SQLite is needed anywhere) and runs on
`scratch` with the Dart runtime, that bundle and a `/tmp` (zip downloads); `STORAGE_VOLUME_PATH=/data` is a volume. Bump the image tag with `.fvmrc`. The orchestrator
probes the public `GET /{admin}/health` (Winter's `Route.health`: database and a write to the
volume, `503` when one fails); how to back up the volume is in `service/README.md`.

### Console (run from `console/`)

```bash
fvm flutter pub get
fvm dart run slang                                              # after editing lib/i18n/*.i18n.yaml
fvm flutter run -d chrome --web-port=8081
fvm flutter analyze
fvm flutter test                                                # on the VM, no browser
```

- Runtime config comes from `web/env.js` (`window.env`: `SERVICE_URL`, `ADMIN_PREFIX`), versioned
  with the values of a local service. `ADMIN_PREFIX` must match the service. `console/Dockerfile` builds the web app with
  the Flutter of `.fvmrc` (bump its `FLUTTER_VERSION` with it), on the builder's platform (the web
  files are the same for every arch), and serves it with nginx (published as
  `ghcr.io/root-101/feather-io-console`); the
  image's envsubst fills `docker/env.js.template` into `env.js` from the container's env when it
  starts. nginx sends a CSP (`docker/security_headers.conf`, included in every `location` with
  its own `add_header`): only the build's scripts, so `web/index.html` has no inline scripts
  (`web/splash.js`) and the build skips the CDN (`--no-web-resources-cdn`, CanvasKit is served by
  nginx).
  `docker-compose.yml` at the root starts the published images of the service (volume) and the
  console, with the secrets in `.env` (`.env.example`).
- Tests (`test/`, `bloc_test` + `mocktail`) run on the VM. Code that needs the browser
  (`dart:js_interop`, `package:web`, Dio's browser adapter, `window.env`) lives only in the
  `*_web.dart` adapters (`adapter/`, `config/env_web.dart`), exported with
  `if (dart.library.js_interop)` next to a `*_vm.dart` that does nothing; never import it
  elsewhere, or the tests stop compiling.
- On web, Dio sets the XHR timeout to `connectTimeout + receiveTimeout` (20 s) for the **whole**
  request, upload included. Requests that can take longer (uploads, downloads) pass
  `connectTimeout`/`receiveTimeout` = `Duration.zero` (no limit) and rely on a `CancelToken`.
- On web, Dio reports 401/403 as `connectionError` rather than `badResponse`.
  `ApiExceptionConverter` therefore maps web connection errors to `GlobalExceptionType.auth`.
- Errors of the service are Problem Details: `ApiExceptionConverter` keeps their `detail`, their
  status and their `code` (`GlobalException.errorCode`, compared with `hasCode`), and a 422
  becomes `ValidationError`s from its `violations` (`fieldName` = the form field). Network errors
  carry a `GlobalExceptionCode`, and views show any error with `exception.intlMessage` (translated
  by its code), never `exception.message`. The language goes in `Accept-Language`
  (`LanguageHeaderInterceptor`).

## HTTP contract (both sides)

- JSON keys are `snake_case`; Dart properties are `camelCase` (e.g. `size_bytes` ↔ `sizeBytes`,
  `access_token` ↔ `accessToken`).
- Auth is JWT (`Authorization: Bearer …`) for the console and AWS SigV4 for native S3 clients. The
  old `x-feather-access`/`x-feather-secret` header auth no longer exists.
- When a field is renamed, change the service model's `toJson`/`fromJson` **and** the console DTO in
  the same change.

## Service architecture

The service follows the Winter service standard (the `winter-service-standard` skill, as Dumpling),
with the S3 API as the protocol imposed from outside that the standard describes. Exceptions, on
purpose: the admin API keeps its paths and keys (`/bucket/{bucket}` in the singular,
`/access-keys/{id}`, `admin.bucket.get`): renaming them would break every client for no new
behaviour.

**Bootstrap.** `FeatherIO.setUp()` in `lib/main.dart` registers deserializers on the ObjectMapper (
`om`), puts the infrastructure into Winter's `di` (`AppDatabase`, `SecretCipher`, `JwtService`,
`LoginRateLimiter`), registers every repo, service and controller (`config/dependencies.dart`,
`putLazy`; they find each other with `final X x = di.find();`, never `X()`) and returns the
router, filters and security (`FeatherApp`); `start()` serves them with `Winter.start`, and the
tests in memory. The router has the `.routing` of `AdminController` and `S3Controller`, the
routing classes: they only declare routes, the handlers live in the feature controllers
(`BucketAdminController` for the admin operations on a bucket). `S3Controller`
only holds the S3 routes: S3 multiplexes several operations on one method and path (by query and
headers), so each route hands the request to its operation in `BucketController`,
`ObjectController` or `MultipartController`. What those read from a request (bucket, key, stored
headers, storage class, copy conditions, the multipart permission) is the `S3Request` extension.
`lib/feather.dart` is the barrel file that re-exports Winter and every feature. Source files import
`package:service/feather.dart`, never `package:winter/winter.dart` or individual files. Each folder
has a barrel (`admin.dart`, `anonymous_access.dart`, `s3.dart`, `buckets.dart`, …) that must export every new
file.

**Two APIs share one router.**

- S3 API is mounted at `/`, with path-style `/{bucket}/{key|.*}`.
- Admin API is mounted at `/{ADMIN_PREFIX}` and always returns JSON.
- Admin paths start with `_` so they cannot collide with valid bucket names. `S3BucketNameFilter`
  validates bucket names on both parents. `ReservedBucketFilter` blocks `RESERVED_BUCKET_NAMES` plus
  the admin prefix, and is attached per route rather than to the parent.
- Filters on a parent route are inherited by its children. To stop a parent's `AuthFilter` from
  applying to child routes, gate it with
  `shouldFilter: (r) => r.route?.key == '<own key>'`, as `s3.list-objects` does.

**Auth and authorization.**

- The global filter is `JwtFilter`. It populates the `securityContext` from a `Bearer` token issued
  by `POST /{admin}/login`; `JwtService.verifyToken` also requires an `exp` claim, so no token can
  live forever. Login is rate limited per client IP by `LoginRateLimiter` (in DI): every failure
  waits `LOGIN_FAILURE_DELAY_MS` (1 s) and `LOGIN_MAX_FAILURES` (10) failures in a row lock the IP
  for `LOGIN_LOCK_SECONDS` (15 min, `429` + `Retry-After`, even with good credentials); a success
  clears it. The IP is `request.clientIp` (an IPv6 by its /64, `defaultClientId`), and
  `TRUSTED_PROXIES` becomes Winter's `ServerConfig.trustedProxies`, so `X-Forwarded-*` are ignored
  unless proxies are declared. Credentials are compared in constant time (`Secrets.sameText`, the
  one helper, also for SigV4 signatures). That endpoint (`AuthService`) checks
  `FEATHER_ACCESS`/`FEATHER_SECRET` and issues a token with `Permissions.all`.
- A general `RateLimiterFilter` (Winter's) is the first global filter: `RATE_LIMIT_REQUESTS` (2000)
  requests per IP every `RATE_LIMIT_WINDOW_SECONDS` (60), 0 disables it; the number comes from
  measured client bursts (see `DECISIONS.md`). It throws Winter's 429, which `S3ExceptionHandler`
  turns into `503 SlowDown` on the S3 API (what S3 clients retry) and a translated 429 on the admin
  API, both with `Retry-After` and the `RateLimit`/`RateLimit-Policy` headers (IETF draft).
- `S3SigV4Filter` handles native S3 clients and is registered only on the S3 parent route, so the
  admin API accepts JWT only. `JwtFilter` is registered globally and again on both parents.
  `JwtFilter` and `S3SigV4Filter` both skip themselves (`shouldFilter`) once the request is
  authenticated. `S3SigV4Filter` accepts the signature in the `Authorization` header or in the
  query (presigned URL: `X-Amz-Signature`, `X-Amz-Date`, `X-Amz-Expires` up to 7 days), and passes
  through requests with neither, so an unauthenticated request gets a 401 from the route's
  `AuthFilter`. Like S3, a signature more than 15 minutes away from the server clock is
  `RequestTimeTooSkewed` (`S3SigV4Filter.maxClockSkew`; it stops replaying captured requests), the
  credential scope must be the signature's day, and a presigned URL can't be dated in the future
  (that would stretch it past the 7-day maximum). When the client signs the body's sha256 (a hex
  `x-amz-content-sha256`), the filter wraps the body and fails with `XAmzContentSHA256Mismatch`
  after reading it if it doesn't match, so a captured request can't be replayed with another body
  (`UNSIGNED-PAYLOAD` and `STREAMING-…` bodies are not checked). Like S3, every `x-amz-*` header
  of the request must be in `SignedHeaders` (`AccessDenied` otherwise; the routes pick the
  operation by them, and an unsigned `x-amz-copy-source` would turn a presigned PUT into a copy),
  except `x-amz-content-sha256` (bound by the payload hash) and the ACL headers, which are
  ignored. Authentication errors never
  include internal details. The `Authorization` fields may be separated by `,` with or without a space (s3cmd
  sends none). Canonical query names and values, and the paths `PresignService` builds, are encoded
with `SigV4Signer.uriEncode` (everything but `A-Za-z0-9-_.~`, like AWS; `Uri.encodeComponent`
leaves `!'()*` alone and the signature would not match); `test/security/sig_v4_signer_test.dart` checks it
against the AWS docs example. The SigV4 maths live in `security/logic/sig_v4_signer.dart` (`SigV4Signer`), shared
  with `PresignService`, which signs `GET` URLs with the service keys for
  `POST /{admin}/bucket/{bucket}/presign` (the console has no secret key, so it asks the service).
  The URL uses `PUBLIC_URL` (scheme, host and port, validated at start-up) or, without it, the
  scheme and `Host` of that request; a proxy in front must keep the original `Host`, because the
  host is part of the signature.
- **Access keys** (`admin/access_keys/`, tables `access_key` + `access_key_grant`): besides the
  root key of the env, S3 clients sign with managed keys (`FIOK` + 16 chars, 40-char secret).
  The secret is stored encrypted by `SecretCipher` (AES-256-GCM, key = sha256 of
  `KEYS_ENCRYPTION_SECRET`, the key id as associated data; `security/logic/secret_cipher.dart`)
  because SigV4 needs it back, and the API only returns it on create and on
  `POST /{admin}/access-keys/{id}/secret`. `S3SigV4Filter` looks the key up
  (`AccessKeyService.findForSignature`), answers `InvalidAccessKeyId` when it is unknown, disabled
  or expired, and authenticates with the `AccessKeyModel` as the principal and the permissions of
  its level on the request's bucket (`S3SigV4Filter.keyPermissions`: `readOnly` = list/get,
  `writeOnly` = put/delete/multi-delete, plus `s3.list-buckets`; create/delete bucket only with
  write access to every bucket). The controller reads the principal for what the route can't see:
  ListBuckets only lists the key's buckets and a copy needs `canRead` on the source bucket (or a
  public read rule on the source key). Only
  the root key logs in to the console, so the admin API never sees a managed key. `last_used_at`
  is written at most once a minute per key (`AccessKeyService.touch`). Deleting a bucket deletes
  its grants. See `DECISIONS.md`.
- Each route declares its own permission with
  `AuthFilter(rule: hasPermission(Permissions.s3PutObject) | hasPermission(Permissions.anonymous(Permissions.s3PutObject)))`.
  The S3 routes pass `cacheControl: null`, so, like S3, a response only has the `Cache-Control`
  stored with its object (Winter adds `private` by default, which the admin API keeps).
  Route keys and permission names match (`s3.*`, `admin.*`).
- Every permission is a constant of `Permissions` (`security/permissions.dart`), never typed again:
  the login token gets `Permissions.all`, an access key the sets `s3Read`/`s3Write`. A new endpoint
  needs its route key, an `AuthFilter` **and** its permission in `Permissions` (and in `all`);
  `test/security/routes_test.dart` reads the `hasPermission` of every route and checks it. An
  admin endpoint also needs its `docs:` (see *OpenAPI*).
- `AnonymousAccessFilter` runs on the S3 parent after the SigV4 filter, for unauthenticated
  requests and, as in AWS, for requests signed with an access key that lacks the route's permission
  (it adds the rule's `s3.anonymous.*` permissions to the key's, which stays the principal; a copy
  from a public read prefix is allowed through `ObjectController.copySource`). It looks up the bucket's prefix rules (`anonymous_rule` table, via
  `AnonymousAccessService.findMatchingRule`) and grants the `s3.anonymous.*` permissions of the
  first matching rule. A rule without `*` is a prefix; with `*` (any characters, `/` included) the
  whole key must match, so `fotos/*.jpg` doesn't open `fotos/a.jpg.zip`; everything else matches
  literally (`AnonymousAccessService.matches`). A listing checks its `prefix`, and it returns every
  key that starts with it, so only rules that cover any longer key open it (no `*`, or ending in
  `*`): `fotos/*.jpg` would list `fotos/a.jpg.zip` through the prefix `fotos/a.jpg`. It covers
  list/get/put/delete object; multi-delete is never anonymous, because its keys come in the body.
  Deleting a bucket deletes its rules, and creating one clears any rules or key grants left with
  its name.

**Folder layout.** Every feature (or sub-feature) under `lib/features/` uses the same folders:

| Folder           | Layer      | Contents                                                     |
|------------------|------------|--------------------------------------------------------------|
| `controller/`    | Controller | Routes, request parsing, content negotiation (`S3Response`). |
| `filter/`        | Controller | Winter `Filter`s specific to the feature.                    |
| `logic/model/`   | Model      | Typed models and request/response classes.                   |
| `logic/service/` | Service    | Business logic, validation, file I/O.                        |
| `repo/`          | Repository | Drift table access only.                                     |

A parent feature keeps what its sub-features share, and each sub-feature has its own folders:

- `admin/` (`admin_controller.dart` with the admin routes) with `auth/`, `buckets/` (the admin
  operations on a bucket), `anonymous_access/`, `access_keys/` and `stats/` (the statistics of the
  console's *Overview*).
- `s3/` (`s3_controller.dart` with the S3 routes, `s3_request.dart`, `s3_response.dart`;
  `filter/`; `utils/` with `AwsChunkedDecoder`, `S3Validator` and `S3Xml`) with `buckets/`
  (`BucketService`: their folder, metadata and what goes away with them), `objects/`
  (`ObjectService`: objects on disk, `ObjectMetaService`, `PresignService`) and `multipart/`.

Outside `features/`: `config/` (env, dependencies), `core/` (what every feature shares:
`S3Exception`, `S3ErrorCode` and `S3ExceptionHandler`), `db/` (Drift: `database.dart` and a file
per feature in `tables/`), `i18n/`, `security/` (JWT, SigV4, secrets) and `xml/` (the XML mapper).

**Layer rules.**

- Controller is the **only** layer that touches HTTP formats: `Content-Type`, `Accept`, and
  choosing between the `toJson()` and the `toXml()` of a model. Use Winter abstractions (`RequestEntity`, `ResponseEntity`, `Route`,
  `ObjectMapper`), never `dart:io`'s `HttpRequest`. A body is read with `body<T>()`, `bytes()`,
  `readAsString()` (text, 400 if it isn't UTF-8) or `read()` (a stream); a filter passes a changed
  request with `request.copyWith(...)`.
- Services and repos return typed models (`BucketModel`, `ListObjectsResponse`…), `File`s or
  `Stream<List<int>>`. They never build raw JSON maps or XML for responses, nor inspect headers.
- Repos never know about `Content-Type` or HTTP.
- Avoid `dynamic`; use `Map<String, dynamic>` only for raw JSON input, otherwise strict models.
- Don't add dependencies for things Dart core or Winter already cover.

**Models / serialization.** JSON is hand-written, without interfaces: a model has a
`Map<String, Object?> toJson()` (Winter finds it by itself) with the `snake_case` names. Dates go
out with `toJsonDate()` (ISO 8601 in UTC with milliseconds, never epoch numbers), every moment is
`utcNow()` and a wait or deadline a `Stopwatch` (`core/time.dart`). Request
models have a `fromJson` factory that reads each field with `json.field<T>('json_name')` (never
casts: a wrong body is then a 400 that names the field, `$.buckets[0]: expected an object, got a
string`), **and** a `Deserializer<T>.json(T.fromJson)` in `main.dart`; a list of objects
(`json.field<List<CompletedPart>>`) needs its element registered too. They are read with
`request.body<T>()`, which also validates a `Validatable` (422): never call `validate()` again
in the controller, except after `body<T>(validate: false)` (CreateBucket, whose optional body may
be XML). Validation is `ConstraintValidatorContext()..field('name', value).notNull().size(...)`,
a nested list with `validEach()` (`buckets[0].access`) and a rule of the service with
`.custom((value) => message or null)`. Admin request and response models have a
`static final example` for the OpenAPI document. No `build_runner` except Drift.

**Content negotiation (S3 only).** XML is S3-compliant and the default; the console always asks
for JSON. A model answered by the S3 API implements `XmlSerializable` (`XmlElement toXml()`, next
to its `toJson()`), and the controller returns `S3Response.ok(request, model)`, which picks the
JSON when `Accept` has `application/json` and the XML otherwise. When the two forms differ (the
JSON of ListBuckets is the list, the XML a `ListAllMyBucketsResult`), a small model holds what
the XML needs (`BucketListModel`, `PartListModel`…) and its `toJson()` returns the list.

The XML mapper (`lib/xml/`, no package) is `XmlElement`: built with `XmlElement(name, elements:)`
and `XmlElement.leaf(name, value)`, written with `toXmlString()` (declaration, indentation, every
text and attribute escaped), and read with `XmlElement.parse(body)` (`child`, `children`,
`childText`; prefixes dropped, entities and CDATA decoded, anything malformed is a
`FormatException`). Request bodies have a `fromXml` factory (`DeleteObjectsRequest`,
`CompleteMultipartRequest`) and the controller turns a `FormatException` into `MalformedXML`.
`S3Xml` has what the S3 documents share: the root with the S3 namespace, `<Owner>` (`feather-io`,
which some clients require), the ETag between quotes and the dates in UTC with milliseconds
(`2026-10-02T14:22:35.000Z`). `S3Exception.toXml()` is the `<Error>`, with the `RequestId`.

`multiDelete` reads the S3 `<Delete>` XML or, with a JSON `Content-Type` or body, the console's
JSON (at most 1000 keys). CreateBucket and PutObject answer like S3, with no body: CreateBucket
with a `Location` header, PutObject with its `ETag`. GetBucketLocation (`GET /{bucket}?location`,
served by the list-objects route) always answers an empty XML `LocationConstraint`
(`us-east-1`).

`UnsupportedSubresourceFilter` (S3 parent) answers `501 NotImplemented` to the subresources the
service does not implement (`?versioning`, `?policy`, `?tagging`, `?acl`, `?legal-hold`…). Without it they would fall into
the normal routes (`PUT /{bucket}?versioning` would create the bucket). A newly implemented
subresource must be removed from its list. Two reads are answered anyway, because clients ask for
them before other operations: GetObjectTagging (`GET /{bucket}/{key}?tagging`, an empty `TagSet`;
the AWS CLI asks before a multipart copy) and GetBucketVersioning (`GET /{bucket}?versioning`,
never enabled; rclone asks before a purge).

**Errors.** Every JSON error is a Problem Details (RFC 9457, `application/problem+json`:
`type`, `title`, `status`, `detail`), as Winter answers them.

- S3 errors (from services and S3 filters) throw
  `S3Exception(S3ErrorCode.x, message: …, resource: …)` (`core/`), or
  one of its named constructors (`invalidBucketName`, `invalidKey`, `noSuchBucket`, `noSuchKey`).
  It is an `ApiException`: `detail` is the message and the extensions `code` and `resource`. Each
  `S3ErrorCode` carries the AWS code and its HTTP status; add new codes there.
- `S3ExceptionHandler` (registered in `main.dart` with `Winter.context.setUp`) overrides
  `SimpleExceptionHandler.handle`: on the S3 API an `S3Exception` is the S3 `<Error>` XML (with
  its `RequestId`) unless the client accepts JSON, a 413 is `EntityTooLarge` and a 429 is
  `SlowDown`; everything else follows Winter's rules (a 400 of the object mapper with the path of
  the field, a 422 with `violations` (`fieldName`, `message`, `code`, `params`), a 500 that only
  shows the `requestId`).
- What only the admin API can fail (login, access keys, its own query params) throws an
  `AppException(ErrorCode.x, intl.errors.<feature>.<rule>)` (`core/`): its `code` is
  `<feature>.<rule>`, the i18n key without `errors.` (`auth.invalidCredentials`,
  `accessKeys.notFound`); `test/core/error_code_test.dart` checks every code has its message. What
  the two APIs share (a bucket, an object, through the same services) keeps its `S3Exception` and
  S3 code on both, so one failure never has two codes.
- Messages are translated, codes never (`DECISIONS.md` §7). The texts live in
  `lib/i18n/en.i18n.yaml` (base, with the parameter types) and `es.i18n.yaml`, generated by slang
  (`fvm dart run slang`, generated code versioned). Any code reads them with the `intl` getter
  (`lib/i18n/i18n.dart`), in the language of the request in progress (Winter's `requestLocale`,
  from `Accept-Language`, English by default), without receiving the request:
  `S3Exception(…, message: intl.errors.s3.noSuchBucket(bucket: name))`,
  `.custom((v) => … ? null : intl.errors.validations.x)`, `.notNull(message: intl.…)`. `intl` is a
  getter: never keep it in a `final` or a `static`, and build validators inside `validate()`.
  Winter adds `Vary: Accept-Language` by itself. A new message goes into both YAML files.
- A controller that wraps a block in `try/catch` must
  `if (e is ApiException || e is DeserializationException) rethrow;` before converting unknown
  errors (a malformed body keeps its 400 with the field).
- Never put the text of an unexpected error in a response (it may hold paths of the server): log
  it with `logger.error(…, error: e, stackTrace: s)` and answer a generic message.

**Statistics.** `StatsFilter` (the first global filter, so it also sees what the rate limit
rejects) feeds `StatsService` with every request: its status, the bytes of an upload and of a
download while their bodies go by, what is in progress, and the change it made to the storage (the
recent activity, by the route key; what the request doesn't say, a handler leaves in
`response.changedBytes`/`changedObjects`). A request only adds to counters in memory; the
`stats-flush` task writes them to the `stats` table every 10 s (a row per minute kept a day and per
hour kept a month, for the total and for each bucket that exists), and `storage-cleanup` deletes the
old rows. `GET /{admin}/stats` answers from memory and `GET /{admin}/stats/history` from the table;
neither they nor the health check are counted or logged (`StatsFilter.isQuiet`). A new route that
changes the storage needs its case in `StatsFilter._change`. See `DECISIONS.md` §12.

**Logging.** Everything goes through Winter's `logger` (never `print`/`stdout`):
`env.serviceLogger` (`LOG_FORMAT`, `LOG_LEVEL`) is set in `FeatherIO.start`, and every line
carries the request id (also in the `X-Request-Id` header). `LoggingFilter` (global) writes the
method, path, status and time of each request; it never logs the query (a presigned URL carries
its signature there) nor bodies, nor a successful health check, and it is left out with
`LOG_REQUESTS=false` (the Docker image). Services log changes of state at `info` and what needs attention
at `warning`, with ids in `fields`, never a secret, token or key typed at login.

**OpenAPI.** `AdminController.routing` serves the OpenAPI 3.1 document of the admin API at
`/{admin}/openapi.json` and Swagger UI at `/{admin}/docs` (both public; the S3 API is left out,
it is the one AWS documents). Each admin route has `docs: RouteDocs(summary:, tags:, request:,
response:, status:, query:)`: the bodies come from the `example` of the models, and the schema
constraints from their `validate()`; security, the 401/403/429 and the error responses are found
by Winter. `test/features/admin/openapi_test.dart` checks it. `docs/api.md` walks through the API with
real requests and responses, and `docs/console.md` says which calls each screen makes: a new or
changed endpoint updates them in the same change.

**Storage & performance.** Buckets are directories under `STORAGE_VOLUME_PATH`. Bucket metadata (
description, color, timestamps), anonymous rules and object ETags live in SQLite via Drift, in
`STORAGE_VOLUME_PATH/.db/feather-io.sqlite` (`AppDatabase.defaultPath`; a dot folder, never listed
as a bucket), so the metadata lives in the same volume as the objects. It is opened in WAL mode with
`synchronous=NORMAL` (`AppDatabase._setUp`, see `DECISIONS.md` §11). A
change of the tables bumps `schemaVersion`, runs `make-migrations` (a snapshot per version in
`service/drift_schemas/`, `lib/db/database.steps.dart` and the schema tests in
`test/db/migrations/`) and adds its `fromNToM` step to `AppDatabase.migration`, with a test that
migrates data; a published step is never edited, a mistake is fixed by a new step. The `bucket`
table gives the bucket list and its manual order (`position`, saved by
`PUT /{admin}/bucket-order`); ListBuckets also takes `?sort=&order=` for the console.
PutObject, CopyObject and CreateMultipartUpload need an existing bucket (`NoSuchBucket` otherwise); only the subfolders of the key are created on the fly. PutObject writes into
`STORAGE_VOLUME_PATH/.tmp/` (a dot folder, never listed) and renames the file into place when the
upload ends, so a failed upload keeps the previous object (CopyObject and
CompleteMultipartUpload also end with `ObjectService.replaceFile`; on Windows an open
target can't be replaced, so it retries for `replaceTimeout` (5 s) and then answers
`503 ServiceUnavailable`, which S3 clients retry); `Md5Tap.write` closes and deletes the file
when the stream fails (`pipe` does not close the sink). Deletes go through
`ObjectService._delete`, which on Windows retries for a few seconds while the file is open
(a download not yet closed, the antivirus scanning a new file). Removing the empty parents of a
deleted object is best-effort and never recursive (`_deleteEmptyParents`): parallel deletes race
for the same folder, and an upload may land in it meanwhile; a leftover empty folder without marker
is not listed. Clients that sign by chunks
(`x-amz-content-sha256: STREAMING-…` or `Content-Encoding: aws-chunked`: mc and recent AWS SDKs/CLI)
send `aws-chunked` bodies; `AwsChunkedDecoder` (controller layer) strips the framing in streaming
for PutObject and UploadPart, without checking chunk signatures or trailing checksums, and answers
`IncompleteBody` for a malformed body only after reading it all (if the request body is not read to
the end, dart:io drops the connection without sending the error). `aws-chunked` is never stored as
the object's `Content-Encoding`. Object payloads must
always flow as `Stream<List<int>>` (`request.read()`, `file.openRead()`): **never** `readAsBytes()`
or `Uint8List` for object data. Multi-object downloads build the zip in a temp file (
`ObjectService.zipObjects`) and stream it with `openAndDeleteTemp`. Winter's
`ServerConfig.maxBodySize` (10 MB by default) is set to `MAX_OBJECT_SIZE`, and `BodySizeFilter` (
global) narrows it by route from the `Content-Length`: `s3.put-object` over `MAX_OBJECT_SIZE` →
`EntityTooLarge`; every other body (read into memory) is capped at 2 MB (413). A `POST`/`PUT`/
`PATCH` without `Content-Length` (empty, as aws-sdk-java-v2's CreateBucket, or chunked) gets its
body wrapped by the filter, which fails with 413 while reading; Winter reads the rest and
discards it, so the client gets the answer (`EntityTooLarge` on the S3 API). Every bucket name goes through
`S3Validator.isValidBucketName` and every key through `S3Validator.isValidKey` (path traversal
protection) before touching the filesystem. Keys can't contain `\`: on Windows it is a folder
separator, so `a\b` would alias `a/b` and could write a folder marker. For the same reason no
segment may be `.` or empty but the last one (`a//b`, `a/./b` and `/a` are another name for a
file; `photos/` is a folder), nor `..` (`..` inside a name, `report..final.pdf`, is fine), and on
Windows none may end in a dot or a space, which Windows drops (`a.` would be `a`). A key and a
folder can't share a name on disk (in S3 they can): an object
under an object (`docs/readme` when `docs` is one) or over a folder that holds objects is
`409 KeyConflict` (not an AWS code), and `replaceFile` always deletes the file written aside when
it fails.

**Folders and listing.** A key ending in `/` is a folder: `PUT /{bucket}/fotos/` creates the
directory with a hidden `S3Validator.folderMarker` file (`.feather-folder`), so empty folders
survive the cleanup of empty parents. Listings show the marker as the key `fotos/` (size 0), stats
and zips skip it, no key may use that name, and a bucket holding only empty folders counts as empty.
Deleting works like S3: `DELETE /{bucket}/fotos/` (or `fotos/` in a multi-delete) removes only the
marker, never the content, and a key without `/` that is a directory deletes nothing. To delete a
folder with its content the console calls the admin endpoint
`DELETE /{admin}/bucket/{bucket}/folder?prefix=fotos/` (`ObjectService.deleteFolder`,
permission `admin.bucket.delete-folder`); `BrowserRepo.deleteObjects` sends the folder keys there and
the rest to the multi-delete. Winter drops the trailing `/` from the `{key}` path param; `S3Request.objectKey` restores it
from the URL. `listFiles` reads the rows of `object_meta`, never the volume: the keys of the prefix after the
last one of the previous page, sorted by code point as in S3 (`ObjectMetaTableRepo.findRange`),
jumping over the rows of a common prefix already listed, so a page costs its own entries whatever
the folder holds. Size, date and ETag come from the row. Objects and common prefixes are paged
together (`max-keys` up to 1000). `total_keys` (the console's "page X of N") is counted only for
the JSON. With `list-type=2` the controller answers ListObjectsV2
(`continuation-token` = base64url of the last key returned, or `start-after`); otherwise
ListObjects V1 (`marker` and `NextMarker`). With `encoding-type=url` keys, prefixes and markers go
URL-encoded (`SigV4Signer.uriEncode` per segment, keeping `/`) with `<EncodingType>url`, because
clients decode them.
With any of `?search=&type=&size=&date=&sort=&order=&offset=` (`ObjectQuery.fromQuery`, which the
console sends and S3 clients never do) the same route answers `ObjectService.searchFiles`: the
level of the prefix (objects and folders, folders first) searched by name, filtered, sorted and
paged by `offset` + `max-keys`, as a `ListObjectsResponse` with `total_keys` and no token
(`ObjectMetaTableRepo.findLevel`; any filter leaves the folders out, the type goes by the
extensions of `ObjectType`).
`PUT` with `x-amz-copy-source` is CopyObject and needs the plain `s3.get-object` permission, so an
anonymous rule can never copy. Copying an object onto itself is only allowed to change its metadata
(`REPLACE`) or storage class, and then only the metadata is rewritten. `HEAD` object is served by the `GET` route (Winter sends the headers
only), which includes `Last-Modified`, `ETag` and `Accept-Ranges`. A file without a known extension
is `application/octet-stream`. `GET`/`HEAD` honour a single `Range` (`bytes=a-b`, `bytes=a-`,
`bytes=-n`) with `206` + `Content-Range`, read with `file.openRead(start, end)`; a range starting
past the end is `416 InvalidRange`, and a malformed or multiple range is ignored (`200` with the whole
object), as in S3. A conditional `GET` is a `304` by itself (Winter, from the `ETag` and
`Last-Modified`), and a failed `If-Match`/`If-Unmodified-Since` a `412 PreconditionFailed`
(`checkPreconditions`).

**Object metadata.** `ObjectMetaService` keeps each object's ETag and headers in the `object_meta`
table, with the file's size and mtime. The headers are the ones S3 stores (`Content-Type`,
`Content-Encoding`, `Content-Disposition`, `Content-Language`, `Cache-Control`, `Expires` and
`x-amz-meta-*`, lowercased): the controller picks them from the request (`_objectHeaders`) on
PutObject, CreateMultipartUpload (kept in `upload.json` until Complete) and CopyObject with
`x-amz-metadata-directive: REPLACE` (otherwise the copy keeps the source's), and GET/HEAD send them
back. Without a stored `Content-Type` it comes from the extension. `x-amz-storage-class` is
validated (`InvalidStorageClass`) and stored like those headers, except `STANDARD`, which S3 never
sends back; a copy takes it from the request, not from the source. A signed `GET` may override the
response headers with `?response-content-type=…` (and `-disposition`, `-cache-control`, …); anonymous
requests can't. An HTML, SVG or XML object (by its final `Content-Type`) is sent with
`Content-Security-Policy: sandbox`, so an uploaded page never runs script in the service's origin
(not every type: a PDF isn't shown in a sandbox). CopyObject and UploadPartCopy check the `x-amz-copy-source-if-*` conditions
(`CopyConditions`, `412 PreconditionFailed`). Uploads compute the md5 while streaming (`Md5Tap`, also used by UploadPart), copies
reuse the source's ETag and multipart stores `md5(part md5s)-N`. On GET/HEAD, a
missing row or one whose size/mtime no longer match (the file changed outside the service) gets its
ETag recomputed by reading the file and saved, keeping its headers; a listing only computes the
ones still empty in its page. Deleting an object, a folder or a bucket, or emptying a bucket, deletes its rows. A folder
with a marker has a row too (the key `fotos/`). The objects, size and last modification of a bucket
(ListBuckets, the bucket detail) are a `COUNT`/`SUM`/`MAX` of its rows, folders left out
(`BucketTableRepo`), never a walk of the volume. `BucketService.reconcile` (in `storage-cleanup`)
makes the rows match the volume and logs what it fixed in each bucket: files changed outside the
service only count after it. A row it writes has an empty ETag, computed on the first read; it
fixes each key inside `ObjectService.forKey`, and deletes no row of a bucket it couldn't read whole.
Listings read the table too, so a file copied by hand is listed after the reconciliation, and one
deleted by hand until then (or until a GET of it answers 404, which forgets its row). `metaOf`
keeps the rows of the objects read last in memory (`_cache`, 10 000): every write of the table goes
through `ObjectMetaService` and must drop its row (`_drop`, `_dropAll`), never `repo.save` or
`repo.delete` from elsewhere. A read gets the file and its stat with one call
(`ObjectService.statFile`).

**Multipart upload.** `MultipartService` implements CreateMultipartUpload (
`POST /{bucket}/{key}?uploads`, route `s3.post-object`), UploadPart (`PUT ?partNumber=&uploadId=`,
on `s3.put-object`, `ETag` header = md5 of the part), CompleteMultipartUpload (`POST ?uploadId=`, S3
XML or JSON `{"parts": [{"part_number", "etag"}]}`) and AbortMultipartUpload (`DELETE ?uploadId=`).
All need `s3.put-object` (no anonymous multipart): Create and Complete get it from the POST route,
but UploadPart, Abort, ListParts and ListMultipartUploads go through PUT/DELETE/GET routes that
accept anonymous rules, so their handlers call `_requireUploadPermission` (an anonymous writer
could otherwise list, overwrite parts of or abort other users' uploads). Pending uploads live in
`STORAGE_VOLUME_PATH/.multipart/<uploadId>/` (`upload.json` + `<n>.part`/`<n>.etag`); a dot folder
is not a valid bucket, so it isn't listed. Complete checks ascending order, ETags and the 5 MiB
minimum of every part but the last, joins the parts inside the upload folder and moves the result,
so the object never shows half-written; the final ETag is S3's `md5(part md5s)-N`. Deleting a bucket
aborts its uploads. A daily task of Winter's `Scheduler` (`storage-cleanup` in `main.dart`, also
when the server starts) aborts the uploads started more than 7 days ago
(`MultipartService.abortStale`, like S3's `AbortIncompleteMultipartUpload`) and deletes the
files of `.tmp/` older than a day (`ObjectService.deleteStaleTemps`), what a dead process leaves, and
then reconciles `object_meta` (see *Object metadata*). The upload id is validated as 32 hex chars before it touches a path. ListParts
(`GET /{bucket}/{key}?uploadId=`, served by the get-object route) lists the uploaded parts with
`part-number-marker`/`max-parts`, and requires `s3.put-object` like the rest of multipart. ListMultipartUploads (`GET /{bucket}?uploads`, list-objects route) lists the
pending uploads of the bucket, sorted and without paging. UploadPartCopy (`PUT ?partNumber&uploadId`
with `x-amz-copy-source` and optionally `x-amz-copy-source-range: bytes=a-b`) feeds UploadPart with
`ObjectService.readForCopy`. CORS exposes `ETag` so the console can read it.

**S3 compatibility.** `service/tool/s3_compat/` runs real S3 clients in Docker against a running
service: `run.sh` (AWS CLI v2 and rclone batteries, `awscli.sh`/`rclone.sh`) and `run.sh mint`
(MinIO Mint, 15 suites of AWS/MinIO SDKs, s3cmd and mc, ~5 min). Check the service log too:
clients retry, so a 500 may only show up there.

**Performance.** `service/tool/benchmark/` runs MinIO's warp against the service in Docker
(throughput by object size and clients, listings by bucket size, ListBuckets, memory, the rate
limit) and MinIO as a reference; `report.py` writes `RESULTS.md` (see its README). Run it after a
change meant to make the service faster, and update the reading of the numbers in `report.py`.

**Which tests to run.** `dart test` catches regressions in what already works (every endpoint,
its edge cases and every bug found so far), but it checks responses against our reading of the S3
spec. Real clients parse the XML strictly, sign in their own way and chain calls nobody expects,
and almost every incompatibility so far was found by them, not by `dart test`:

| When                                                                | Run                                                       | Time     |
|---------------------------------------------------------------------|-----------------------------------------------------------|----------|
| Every change                                                        | `fvm dart test` (from `service/`)                         | ~35 s    |
| Touching the S3 API (controller, filters, signatures, XML, headers) | also `service/tool/s3_compat/run.sh` (AWS CLI and rclone) | ~1–2 min |
| Before a release or after big protocol changes                      | also `run.sh mint`, i.e. the *Full test run* below        | ~5 min   |

CI (`.github/workflows/ci.yml`, on `main`, `develop` and pull requests into them) runs the first two rows, the batteries against the
Docker image; Mint stays manual. `release.yml` (on a `v*.*.*` tag) runs the CI and publishes the
images. Both `pubspec.lock` are committed and CI and the Dockerfiles
resolve with `--enforce-lockfile` (after changing a `pubspec.yaml`, run `pub get` and commit the
lock); the actions are pinned by commit SHA, with the version in a comment.

**Full test run.** When asked to run every test (or to refresh the results summary), do all of it
from scratch and regenerate `service/tool/s3_compat/RESULTS.md`. Outputs go to
`service/tool/s3_compat/out/` (gitignored), which is what `report.py` reads:

1. Static analysis: `fvm dart analyze > tool/s3_compat/out/service_analyze.txt` from `service/`,
   and `fvm flutter analyze > ../service/tool/s3_compat/out/console_analyze.txt 2>&1` from `console/`
   (it prints its summary to stderr).
2. Tests: from `service/`, `rm -rf uploads_test` and
   `fvm dart test --reporter json > tool/s3_compat/out/service_tests.jsonl`; from `console/`,
   `fvm flutter test --reporter json > ../service/tool/s3_compat/out/console_tests.jsonl`.
3. A clean service: start it from an **empty scratch folder** with
   `STORAGE_VOLUME_PATH=./uploads_local` (relative, so it doesn't touch `service/uploads_local`),
   `FEATHER_ACCESS=feather-access FEATHER_SECRET=feather-secret-key` (the defaults of `run.sh`; `mc`
   rejects a secret shorter than 8 characters), and its output in a log file. Outside `service/` `fvm` falls back to
   the global SDK, so call the pinned one: `<repo>/service/.fvm/flutter_sdk/bin/dart run
   <repo>/service/lib/main.dart`. Docker Desktop must be running.
4. Clients: `service/tool/s3_compat/run.sh awscli rclone mint` from the repo root.
5. Report: `python service/tool/s3_compat/report.py --server-log <service log>` rewrites
   `RESULTS.md` (date, commit, versions, totals per test file, client and Mint suite, only the
   failures, each Mint failure with its cause, what doesn't work and what isn't tested).
6. Review before committing:
   - Mint failures marked **Unclassified** and any unhandled error in the service log are new:
     investigate them; a real bug is fixed (with its test), a new out-of-scope one goes into
     `REASONS` in `report.py` and *Parked* in `ROADMAP.md`.
   - A new test file needs its line in `TEST_DESC` (`CONSOLE_TEST_DESC` for the console), and a suite whose outcome changed its text in
     `SUITE_STATUS` (both in `report.py`); `NOT_WORKING`/`NOT_TESTED` are kept by hand there too.
   - Stop the scratch service when done.

**Tests.** Rules for new tests:

- Every new feature gets tests. `test/` mirrors `lib/`: a test goes in the folder of what it
  tests (`features/s3/objects/put_object_test.dart`, `features/admin/auth/login_test.dart`,
  `security/`, `xml/`, `i18n/`), and `support/` holds the helpers. `s3_controller_test.dart`
  (in `features/s3/`) holds the happy path (upload → list → get → delete); each endpoint gets its
  own file (`put_object_test.dart`, `list_buckets_test.dart`…).
- Use `TestApp` (`test/support/test_app.dart`): `TestApp(name: …)`, then
  `setUpAll(server.start)` / `tearDownAll(server.stop)`. It sets the env, builds the real service
  with an in-memory SQLite (`FeatherIO.setUp(database: …)`) and serves it in memory
  (`WinterTestClient`: the same filters, routing and security, no port, so files run in parallel),
  logs in to get `server.token`, and creates and deletes `./uploads_test/<name>` (gitignored);
  `fileDatabase: true` uses the real SQLite file inside that folder instead. It sets
  `LOG_LEVEL=warning`, so only problems are printed. Requests go through `server.client` (a
  `package:http` client: `server.client.get(server.url(path))`, `server.client.send(request)`),
  which sends `Host: localhost` (`server.host`, what SigV4 signs). Helpers:
  `server.auth(json: …)`, `server.createBucket(…)` (tolerates an existing one),
  `server.putObject(…, headers: …)` (creates the bucket first and sends bytes without
  `Content-Type`, so reads fall back to the extension) and `server.sigV4(method, path, query: …)`, the
  headers of a native client signed with SigV4 (`access:`/`secret:` sign with an access key created
  in the test). Uploading with `server.client.put` needs the bucket created.
- Only what needs a real socket passes a `port:` (a raw `Socket`, a body that never ends, the
  address it listens on), one distinct port per file. Ports in use: 8087, 8100, 8107, 8117.
- Cover auth (missing or invalid token → 401, wrong login credentials → 403), validation (bad bucket
  names, path traversal, forbidden chars → 400; a 422 reads `body['violations']`, a JSON error
  `body['detail']` and `body['code']`), content negotiation (JSON vs XML, including the S3 error
  code) and edge cases (404, empty lists).
- To send a path traversal that reaches the server, encode the slashes (`..%2F..%2Ffile`). The HTTP
  client normalizes `%2e%2e` segments away.

## Console architecture

**Feature layout.** Each feature is self-contained in `lib/features/<name>/`:

| Path                                     | Contents                                                                                                                                                                                                                                       |
|------------------------------------------|------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------|
| `data/rest/<feature>_client.dart`        | Client extending `BaseClient`; every call passes `options(token: …)`. All DTOs live at the end of the file, each under a `//---------- {NAME} REQUEST/RESPONSE ----------` header. Requests have `toJson()`, responses a `fromJson()` factory. |
| `data/repo/<feature>_repo.dart`          | Receives the client by constructor, maps DTOs to models with extensions (`extension XResponseToModel on XResponse`, `XFormModelToRequest`), wraps every call in `try/catch` → `throw ExceptionConverter.parse(e)`.                             |
| `logic/cubit/`                           | Cubit and its states in the same file.                                                                                                                                                                                                         |
| `logic/model/`                           | Domain models, view models (e.g. `BrowserObjectWrapper`) and form models (`XFormModel`), one per file. No models inside `view/`.                                                                                                               |
| `view/`                                  | `<feature>_screen.dart` entry point, sub-screens, `form/` for dialogs/drawers with data entry.                                                                                                                                                 |
| `<feature>.dart` / `<feature>_init.dart` | Barrel, and the init that builds client + repo (+ cubit) and registers them in DI.                                                                                                                                                             |

**Cross-feature dependencies.** Each concept has one owning feature: `buckets` owns everything about
buckets (`BucketModel`, list/create/delete in `BucketsClient`/`BucketsRepo`/`BucketsCubit`, the list
view `BucketsSubScreen` and the create/edit form `BucketForm`); `browser` owns object navigation (
`BrowserCubit`: list/upload/download/preview/delete objects of the selected bucket);
`anonymous_access` owns a bucket's anonymous rules (it takes the bucket name as a string, so it
depends on nothing); `transfers` owns the background transfer queue, uploads and zip downloads (
`TransfersCubit`, app-wide in DI: transfers keep going across folders, buckets and sections, 2
uploads and 2 downloads at a time, with progress, cancel and retry; files over 16 MiB go multipart
in 8 MiB parts, one after another, so on web only one part is in memory, and a failed or cancelled
upload is aborted; the browser only calls `upload`/`download`, the rail shows `TransfersIndicator`
above the language selector and it opens `TransfersPanel`; finished downloads are handed to the
browser to save, finished uploads fire `BucketChangedEvent`, at most every 2 s per bucket while more
are pending, and it asks before closing the tab while transfers are running); `overview` owns the *Overview* section (`OverviewScreen` at
`/?bucket=&range=`, the home and the first section of the rail: `OverviewCubit` asks for what the service is doing now every 2 s and for
the history of the range when it opens, when the bucket or the range change and once a minute, only
while the section is the one shown and the tab is visible; charts with `CustomPaint`); `access_keys` owns the *Access keys* section (`AccessKeysScreen` at `/keys`: the
root key plus the managed keys, `AccessKeyForm` drawer, `AccessKeySecretDialog`, which shows the
secret once and can't be dismissed until the user confirms it was saved; it reads the buckets
through `BucketsCubit`); `bucket_admin` is the
*Buckets* section (`BucketAdminScreen`, list + detail tabs) and composes `buckets`,
`anonymous_access` and `browser` ("Open in browser" uses `BrowserScreen.navigator.openBucket`). A
feature may consume another feature's models, cubits and views, but never its client or repo, and
dependencies go one way only (`browser` → `buckets`/`transfers`, `transfers` → `buckets`,
`access_keys` → `buckets`, `overview` → `buckets`/`browser`, `bucket_admin` → everything else, never the reverse). A screen that composes several features
provides their cubits (e.g. `BrowserScreen.navigator.builder` provides `BrowserCubit` and
`BucketsCubit`); dialogs opened from it reuse the instance with `BlocProvider.value`.

The console follows the Flutter app standard (the `flutter-app-standard` skill, as Maple
and Dumpling), with the exceptions listed below.

`FeaturesInit.init()` (`features/features_init.dart`) wires all inits. The singleton cubits
(`AuthCubit`, `LanguageCubit`, `TransfersCubit`) are put in DI by their init, listed in
`blocProviders` and, except the language, reset on logout (`_resetCubits()`); screen-scoped cubits
are created in the screen's navigator `builder`, and form cubits by the navigator that opens the
form. Everything is imported through `package:console/app_exporter.dart`.

**State naming.** Every cubit is `with GlobalEventBusCommunication`, so each state also travels on
the bus. States are named after the cubit (its name without `Cubit`, one prefix per cubit), the
concrete ones `final class`:

- `XInitialState`
- `XSearchingState`, `XSearchOkState`, `XSearchErrorState` (fetching a list)
- per action `X<Verb>ingState`, `X<Verb>edOkState`, `X<Verb>ingErrorState` (`AccessKeysUpdating…`,
  `AnonymousAccessDeleting…`, `ShareLinkSigning…`, `AuthLoggingIn…`); the OK states of writes are
  what other features listen to, so grep `onBus<` before renaming one
- forms: `XFormProcessInProgressState`, `XFormProcessingOKState`, `XFormProcessingErrorState`

The browser pages objects: `BrowserSearchState` keeps the loaded `pages` of the folder (contiguous
from the first, each with its `nextContinuationToken`), the `pageIndex` shown and the `pageSize` (
`BrowserPagination`). `objects` is the current page. The search, the filter and the order of the
folder are an `ObjectQuery` that lives in the URL (`BrowserScreen.query`, passed to `cubit.open`
and to `ObjectsSubscreen`): the service applies it to the whole folder
(`BrowserRepo.searchObjects`, paged by offset), and a plain listing keeps the token
(`listObjects`). Dialogs and drawers that act on objects (`ObjectNameDialog`, `MoveObjectsDialog`,
`ObjectDetailsDrawer`) own their cubit (`ObjectActionCubit`, `MoveTargetCubit`,
`ObjectDetailsCubit`) and announce changes with `BucketChangedEvent`, so the browser reloads by
itself.

Views only call cubit methods to run actions; everything a view needs to know comes in the state. A
cubit never exposes public getters for views (e.g. `canGoForward` is a field of
`BrowserSearchState`, filled on every emit, not `cubit.canGoForward`).

Error states carry the `GlobalException` or its `intlMessage`; cubits get it via
`ExceptionConverter.parse(e)`, never `e.toString()`. Cubits read the token from `AuthCubit` (
`auth.auth?.accessToken`) and pass it as `token:` to the repo.

**Exceptions to the standard** (on purpose; never copied into new code as the rule):

| Standard                                         | Here                                                | Why                                                                                                         |
|--------------------------------------------------|-----------------------------------------------------|-------------------------------------------------------------------------------------------------------------|
| `await auth.accessToken`, refreshed when expired | `auth.auth?.accessToken`                            | The service gives one JWT per login, without refresh; a 401 logs out                                        |
| Forms in `AppFormDialog` (admin web)             | Drawers (`FormDrawerTemplate`)                      | The Claude Design canvas draws them as drawers                                                              |
| Tokens `surface/text/border…`, `app.space`       | `primary/neutral/palette`, `app.dimensions.padding` | The names of the canvas and its tokens; renaming them is a redesign of its own                              |
| `GlobalExceptionType` of the standard            | Adds `conflict`                                     | A 409 (name taken, `KeyConflict`) is shown on the field                                                     |
| Light theme                                      | `AppTheme.dark` only                                | The design is dark                                                                                          |
| Facts on the bus are the OK states of writes     | Also `BucketChangedEvent`                           | Four cubits change buckets and three react: one event instead of every writer's states                      |
| `ObjectAction…` / `ObjectDetails…` states        | `ProcessInProgress…` / `LoadingInProgress…`         | The cubit of a dialog that runs one of several actions, and the one of the details drawer, named like forms |
| Version bump and CHANGELOG with each change      | One version for service and console, at release     | Both are released together (root `CHANGELOG.md`)                                                            |

**Globals.** The `app` singleton in `main.dart` exposes DI (`app.di.find<T>()`, backed by GetX —
only `adapter/di.dart` may import `get`), `app.navigator`, `app.dialog`, `app.toast` (`success(text)`, `error(text)`), `app.loading`,
`app.dateFormatter`, `app.storageFormatter`, `app.colors`, `app.dimensions`, `app.assets` and
`app.intl`. Routing is `go_router` in `config/route_config.dart`, and it redirects to login when
`AuthCubit.auth` is null, keeping the location asked for in `/login?from=…`; after logging in the
router itself goes there (only internal paths, otherwise the browser). The session survives
reloads: `AuthRepo` saves only the JWT and its expiry in `FlutterSecureStorage`,
`AuthInit` restores it (`AuthCubit.restore`) before the router is built, and logout deletes it.
The keys typed at login are never stored by the console: the login fields carry `AutofillHints`
inside an `AutofillGroup` (and `TextInput.finishAutofillContext()` on success), so the browser's
password manager offers to save and fill them. Dates follow the app's language because
`MaterialApp.builder` sets `Intl.defaultLocale`. Route names and their query params live in `config/route_names.dart` (
`RouteNames`); every screen navigator's `name` uses them, and a feature opens another feature's
screen through them (e.g. `RouteNames.openBucketSettings(bucket)`), never by importing that screen.

Screens whose state is worth linking keep it in the URL, which is the source of truth: the browser (
`/browser?bucket=&folder=&view_type=`), the *Buckets* section (`/buckets?bucket=&tab=`) and the
*Overview* (`/?bucket=&range=`). An address that is none of the app's shows `NotFoundScreen`
(`RouteConfig.notFound`, the router's `errorBuilder`), with a button to the overview.
Selecting something navigates to the new URL (the screen's navigator has a `show(...)` method), and
the screen reacts to its new params in `didUpdateWidget`; it never keeps its own copy of the
selection. A bucket or folder in the URL that doesn't exist shows a not-found page with a way back.

Cross-cubit events go through `GlobalEventBusCommunication` (`onBus<State>`) and
`GlobalEventBus().fire(…)`. The bus only announces changes that other cubits may or may not be
listening to (e.g. `BucketChangedEvent` keeps the browser and the *Buckets* section in sync). Never
use it for navigation or any action a user triggers and expects to happen: if nobody listens,
nothing happens.

**View rules.**

- Every screen, drawer and dialog exposes one navigator (`static final XNavigator navigator`):
  screens have `name`, `path`, `builder` and `routes()` (`route_config.dart` only places those),
  forms `create(context)` / `edit(context, …)`, other dialogs and drawers `open(…)`. Callers use
  `X.navigator.…`; `DialogTemplate.open` and `FormDrawerTemplate` are only called inside a navigator.
- Use the design system (`design_system/`: `tokens/`, `theme/`, `icons/`, `components/`): `CustomAppBar.build(title: …)`, `PrimaryButton.*`,
  `AppFormInput`, `AppTextSearchField`, `ConfirmDialog`, `FormDrawerTemplate`, colors/dimensions
  from `app.*`. Spacing with `.gap()`.
- Shared states (`features/global/`): `LoadingPage()`, `ErrorPage(message: …, onRetry: …)`,
  `NoDataPage(title: …)`.
- Text is not mouse-selectable: don't add `SelectionArea` or `SelectableText`. Table rows are
  clickable as a whole (hand cursor, and the name of the hovered row underlined, like a link).
- Access cubits with `context.read<T>()` or `app.di.find<T>()`. Keep widgets small.
- Write `BlocListener`/`BlocConsumer` listeners inline in `build` (
  `listener: (context, state) { … }`), never extracted to a separate method such as `_onState`.

**Localization (mandatory).** No user-visible string is hardcoded: every label, hint, tooltip,
dialog text, error message and validation message comes from `app.intl.<key>`, which needs no
`BuildContext` (it works in the splash too). Rules:

- The texts are slang YAML, like the service's: `lib/i18n/en.i18n.yaml` (base, with the
  parameter types, `{name: String}`) and `es.i18n.yaml`, grouped by feature
  (`app.intl.accessKeys.create`, `app.intl.common.cancel`); `fvm dart run slang` generates
  `strings*.g.dart` (versioned), and a key missing in Spanish doesn't compile. Use named
  placeholders (`objects.renamed(name: n)`) and plurals (`moved(plural, param=count)`) instead of
  concatenation.
- Delete keys that are no longer referenced.
- `AppIntl` (`lib/i18n/i18n.dart`) keeps the current language: `LanguageCubit` sets
  `AppIntl.current` (the browser's until the user picks one) and `app.intl` is `AppIntl.texts`; no
  slang `LocaleSettings`. Every `MaterialApp` gets `supportedLocales: AppIntl.supportedLocales` and
  `localizationsDelegates: AppIntl.delegates` (`material_ui`'s `GlobalMaterialLocalizations`), never
  `flutter_localizations`' Material strings, which `material_ui` widgets can't see (any locale but
  English would fail with "No MaterialLocalizations found").
- Exempt: brand-neutral technical tokens (`PDF`, `JSON`, units like `KB`), JSON/header keys, file
  names, log/`toString` output.

**Assets.** SVG icons live in `assets/icons/<group>/` and are only reached through getters in
`design_system/icons/app_icons.dart` (`app.assets.icons.actions.delete.build(...)`). Adding an
icon = file + getter + folder in `pubspec.yaml`; when a getter loses its last use, delete the getter
and the file. `assets/app/app_icon.png` is the app icon (a copy of `docs/design/brand/icon.png`),
shown by both splashes (`app.assets.appIcon`); the web icons in `web/` are made from the brand
PNGs and SVG (`docs/brand.md`) of icon A, the favicon too (`favicon.svg`, `favicon.png` for the
rest).

**Claude Design.** The console has a Claude Design canvas, "Feather IO Console" (in English, like
the docs): https://claude.ai/artifact/XJpCx88PuduoWDgbdcBowC. A faithful replica of the current
screens at 1536×720 (125% Windows scaling), used as the base for the redesign; its "Design system"
page summarizes the tokens and components of `design_system/`.

The brand (icon and presentation images) has its own canvas, "Feather IO Brand":
https://claude.ai/artifact/KeQUsAasyicZhB1xgijBaU. `docs/brand.md` describes it and
`docs/design/brand/` holds its export (the icon as SVG, the source, and PNGs made by
`docs/design/tool/export_brand.py`).

`docs/design/` holds an export of the canvas (a PDF and PNGs of the main screens, made by
`docs/design/tool/export.py`) and `docs/console.md` describes each screen with its URL. A change to
what the console looks like updates the canvas in the same change; before every release, regenerate
the export and review `docs/console.md` (see `docs/design/README.md`).

In canvas artboards, draw coloured icons as inline `<svg>` with `currentColor`. CSS
`mask-image: url(/_blob/…)` renders blank because the artboard iframe is sandboxed; `<img>` works.

