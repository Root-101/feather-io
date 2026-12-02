# The API

A tour of the HTTP API of the service, with real requests and responses (taken from a running
service). The console uses exactly these calls; [`console.md`](console.md) says which one each
screen makes.

The service serves two APIs on the same port (8080 by default):

- **S3 API** at `/`: buckets and objects, path-style (`/{bucket}/{key}`). XML like S3 by default,
  JSON with `Accept: application/json` (what the console asks for).
- **Admin API** at `/{ADMIN_PREFIX}` (`/_admin` by default): what S3 has no operation for (login,
  bucket metadata and statistics, anonymous rules, access keys…). Always JSON. Its paths start with
  `_`, so they can't collide with a bucket name.

The admin API is also described by its OpenAPI document, `GET /_admin/openapi.json`, browsable with
Swagger UI at `/_admin/docs` (log in, then paste the `access_token` in *Authorize*). That document is
generated from the code, so it is the complete reference; this page shows how the calls fit
together.

## Authentication

| Who                                          | How                                                                                                                                       |
|----------------------------------------------|-------------------------------------------------------------------------------------------------------------------------------------------|
| The console (and anything else that logs in) | `Authorization: Bearer <access_token>`, from [`POST /_admin/login`](#log-in). Valid on both APIs                                          |
| S3 clients (AWS CLI, rclone, SDKs)           | AWS SigV4 in the `Authorization` header, or in the query of a presigned URL, with the root key or an access key. S3 API only              |
| Nobody                                       | Only `/_admin/login`, `/_admin/health`, the OpenAPI document and Swagger UI, and objects opened by an [anonymous rule](#anonymous-access) |

Each route needs a permission (`s3.put-object`, `admin.access-key.create`…): the login token has all
of them; an access key, those of its level on the bucket.

Dates are ISO 8601 in UTC (`2026-10-11T02:37:29.000Z`), JSON keys `snake_case`.

## Errors

Every JSON error is a Problem Details (RFC 9457, `application/problem+json`). Errors of the service
add a `code`, which clients decide on: the S3 error code (`NoSuchKey`) for anything about buckets and
objects, on both APIs, with the `resource` it refers to; and `<feature>.<rule>` for what only the
admin API does (`auth.invalidCredentials`, `auth.tooManyLoginAttempts`, `accessKeys.notFound`,
`buckets.missingFolderPrefix`). The `detail` is
in English, or in Spanish with `Accept-Language: es`, and the `instance` is the path of the request
(never its query).

```json
{
  "code": "NoSuchKey",
  "resource": "missing.txt",
  "type": "about:blank",
  "title": "Not Found",
  "status": 404,
  "detail": "The key \"missing.txt\" does not exist.",
  "instance": "/photos/missing.txt"
}
```

Without `Accept: application/json`, the S3 API answers the S3 `<Error>` document, with the request id
of the logs:

```xml
<?xml version="1.0" encoding="UTF-8"?>
<Error>
  <Code>NoSuchKey</Code>
  <Message>The key &quot;missing.txt&quot; does not exist.</Message>
  <Resource>missing.txt</Resource>
  <RequestId>be363eb5-0dac-44e6-91ec-1e20ca8a117e</RequestId>
</Error>
```

A body that can't be read is a `400` naming the field, and one that breaks a rule a `422` with its
`violations` (the console shows each one under its field):

```json
{"type": "about:blank", "title": "Bad Request", "status": 400, "detail": "$.access: expected a string, got an integer", "instance": "/_admin/login"}
```

```json
{
  "violations": [
    {"fieldName": "prefix", "message": "The minimum is 1", "code": "size.min", "params": {"value": 1}}
  ],
  "type": "about:blank",
  "title": "Unprocessable Content",
  "status": 422,
  "instance": "/_admin/bucket/photos/anonymous-access"
}
```

Other common answers: `401` without credentials, `403` without the permission, `429` (admin) or
`503 SlowDown` (S3) above the rate limit, both with `Retry-After`. Every response carries the
rate limit headers of the IETF draft (`RateLimit-Policy: "default";q=2000;w=60`, the limit and its
window in seconds, and `RateLimit: "default";r=1998;t=60`, the requests left and the seconds until
the window frees one).

---

# Admin API

## Health

```http
GET /_admin/health
```

```json
{"status": "pass", "checks": {"database": [{"status": "pass"}], "storage": [{"status": "pass"}]}}
```

`application/health+json` (the format of monitors and gateways); `503` with `"status": "fail"`
when the database or the volume fail. Public and never cached; for the
probes of an orchestrator or a load balancer.

## Log in

```http
POST /_admin/login
Content-Type: application/json

{"access": "feather-access", "secret": "feather-secret-key"}
```

```json
{"access_token": "eyJhbGciOiJIUzI1NiIsInR5…", "expires_in": 43200000, "expire_at": "2026-10-09T12:00:00.000Z"}
```

`access` and `secret` are the service's `FEATHER_ACCESS` and `FEATHER_SECRET` (access keys can't
log in). The token lasts 12 hours (`expires_in` in milliseconds, `expire_at` a date like every other).
Wrong credentials:

```json
{"code": "auth.invalidCredentials", "type": "about:blank", "title": "Forbidden", "status": 403, "detail": "Invalid credentials"}
```

Every failure waits a second, and 10 in a row lock the IP for 15 minutes (`429`
`auth.tooManyLoginAttempts`, with `Retry-After`).

## Buckets

### Details and statistics

```http
GET /_admin/bucket/photos
```

```json
{
  "name": "photos",
  "object_count": 3,
  "size_bytes": 18,
  "creation_date": "2026-10-11T02:37:29.000Z",
  "last_modified": "2026-10-11T02:37:31.160724Z",
  "description": "Photos of the 2026 trip",
  "color": 4290909806
}
```

`color` is an ARGB integer (`0xFFC0156E`), or `null`.

### Edit description and color

```http
PUT /_admin/bucket/photos
Content-Type: application/json

{"description": "Trip photos", "color": 4280391411}
```

Answers the bucket as above, with the new values. Both fields are replaced (`null` clears them).

### Order of the buckets

```http
PUT /_admin/bucket-order
Content-Type: application/json

{"buckets": ["photos", "backups", "documents"]}
```

`204`. The manual order that ListBuckets answers: the names first to last. Buckets left out go
after them, in the order they had, and names that are not buckets are ignored. A new bucket goes
last. An empty list or a repeated name is a `422`.

### Empty a bucket

```http
DELETE /_admin/bucket/photos/objects
```

`204`. Deletes every object and keeps the bucket, its metadata and its rules.

### Delete a folder with its content

```http
DELETE /_admin/bucket/photos/folder?prefix=2026/
```

`204`. S3 has no such operation: deleting the key `2026/` only removes the empty folder.

### Presigned URL

```http
POST /_admin/bucket/photos/presign
Content-Type: application/json

{"key": "2026/beach.jpg", "expires_in": 3600}
```

```json
{
  "url": "http://localhost:8080/photos/2026/beach.jpg?X-Amz-Algorithm=AWS4-HMAC-SHA256&X-Amz-Credential=feather-access%2F20261011%2Fus-east-1%2Fs3%2Faws4_request&X-Amz-Date=20261011T023733Z&X-Amz-Expires=3600&X-Amz-Signature=872a1fc3…&X-Amz-SignedHeaders=host",
  "expires_at": "2026-10-11T03:37:33.844464Z"
}
```

A `GET` URL signed with the service keys (the console has no secret to sign it), valid for
`expires_in` seconds, at most 7 days. It uses `PUBLIC_URL` when set, otherwise the scheme and `Host`
of this request.

### Download as a zip

```http
POST /_admin/bucket/photos/download
Content-Type: application/json

{"keys": ["2026/", "notes.txt"]}
```

```http
HTTP/1.1 200 OK
Content-Type: application/zip
Content-Disposition: attachment; filename="download_1791686254154.zip"
```

Keys ending in `/` add the whole folder.

## Anonymous access

Rules that open part of a bucket to requests without credentials. `access` is `readOnly` (list and
download), `writeOnly` (upload and delete) or `readWrite`. A `prefix` without `*` covers every key
that starts with it; with `*` (any characters, `/` included) the whole key must match.

```http
GET /_admin/bucket/photos/anonymous-access
```

```json
[{"prefix": "public/", "access": "readOnly"}]
```

Create, or replace the rule of the same prefix:

```http
POST /_admin/bucket/photos/anonymous-access
Content-Type: application/json

{"prefix": "public/", "access": "readOnly"}
```

```json
{"prefix": "public/", "access": "readOnly"}
```

Delete:

```http
DELETE /_admin/bucket/photos/anonymous-access
Content-Type: application/json

{"prefix": "public/"}
```

## Access keys

Keys for S3 clients besides the root key. A key has one level on every bucket (`all_buckets`) or a
level per bucket (`buckets`), never both.

```http
GET /_admin/access-keys
```

```json
{
  "root_access_key_id": "feather-access",
  "keys": [
    {
      "access_key_id": "FIOKDM2KRXIE2NME33KB",
      "name": "Backups",
      "enabled": true,
      "expired": false,
      "all_buckets": null,
      "buckets": [{"bucket": "photos", "access": "readWrite"}],
      "expires_at": null,
      "created_at": "2026-10-11T02:37:35.000Z",
      "last_used_at": null
    }
  ]
}
```

### Create a key

```http
POST /_admin/access-keys
Content-Type: application/json

{
  "name": "Backups",
  "enabled": true,
  "all_buckets": null,
  "buckets": [{"bucket": "photos", "access": "readWrite"}],
  "expires_at": null
}
```

`201` with the key and, **only in this answer**, its secret:

```json
{
  "access_key_id": "FIOKDM2KRXIE2NME33KB",
  "name": "Backups",
  "enabled": true,
  "expired": false,
  "all_buckets": null,
  "buckets": [{"bucket": "photos", "access": "readWrite"}],
  "expires_at": null,
  "created_at": "2026-10-11T02:37:35.000Z",
  "last_used_at": null,
  "secret_access_key": "LLRVwK6sfeWzG5awZrFzUy356UowKum6GSoF0QzY"
}
```

### Update a key

```http
PUT /_admin/access-keys/FIOKDM2KRXIE2NME33KB
Content-Type: application/json

{"name": "Backups", "enabled": false, "all_buckets": "readOnly", "buckets": [], "expires_at": "2027-01-01T00:00:00.000Z"}
```

Answers the key (without the secret). This one now reads every bucket, is disabled and expires at
the start of 2027.

### Regenerate the secret

```http
POST /_admin/access-keys/FIOKDM2KRXIE2NME33KB/secret
```

Answers the key with its new `secret_access_key`; the old one stops working.

### Delete a key

```http
DELETE /_admin/access-keys/FIOKDM2KRXIE2NME33KB
```

`204`. Clients using it get `403 InvalidAccessKeyId` right away.

## Statistics

What the console's *Overview* shows, for every bucket or, with `?bucket=`, for one. Neither of
these two requests (nor the health check) is counted as a request or written to the log.

### Now

```http
GET /_admin/stats
GET /_admin/stats?bucket=photos
```

Answered from memory, made to be asked every few seconds: the last 5 minutes in slots of
`slot_seconds` (the bytes that came in, the bytes that went out and the requests of each slot,
oldest first; the slot in progress is left out), the uploads and downloads in progress, the last
20 changes of the storage and the process. A multipart upload is one upload in progress from its
first part until it is completed or aborted (or 10 seconds go by without a part), whatever the gaps
between its parts.

```json
{
  "bucket": null,
  "at": "2026-12-01T21:42:52.601Z",
  "slot_seconds": 2,
  "uploads_in_progress": 1,
  "downloads_in_progress": 0,
  "bytes_in": [0, 6400000, 6020000],
  "bytes_out": [0, 6000000, 6400000],
  "requests": [0, 9, 8],
  "activity": [
    {
      "at": "2026-12-01T21:42:52.358Z",
      "operation": "upload",
      "bucket": "photos",
      "key": "2026/trip/img_0412.jpg",
      "size_bytes": 4404019,
      "objects": null,
      "actor": "access_key",
      "actor_name": "Upload form"
    }
  ],
  "service": {
    "version": "1.4.0",
    "started_at": "2026-12-01T21:32:51.143Z",
    "uptime_seconds": 601,
    "memory_bytes": 90177536,
    "database_bytes": 4214240
  }
}
```

The three series have 150 values each (shortened above).

| `operation`      | What changed                                    | `key`      | `size_bytes` | `objects` |
|------------------|-------------------------------------------------|------------|--------------|-----------|
| `upload`         | An object uploaded (a multipart one, completed) | The object | Its size     | -         |
| `copy`           | An object copied                                | The copy   | Its size     | -         |
| `delete`         | One object deleted, or several in one request   | The object | -            | How many  |
| `delete_folder`  | A folder deleted with its content               | The folder | -            | How many  |
| `bucket_created` | A bucket created                                | -          | -            | -         |
| `bucket_deleted` | A bucket deleted                                | -          | -            | -         |
| `bucket_emptied` | Every object of a bucket deleted                | -          | -            | How many  |

`actor` is `console` (the token of the login), `root_key` (an S3 client that signs with the root
key), `access_key` (with its name in `actor_name`) or `anonymous` (an anonymous rule). Only changes
that ended well are listed, never a read nor an error, and the list lives in memory: a restart
empties it.

### History of a range

```http
GET /_admin/stats/history?range=24h
GET /_admin/stats/history?range=7d&bucket=photos
```

| `range`         | A point every | Points |
|-----------------|---------------|--------|
| `1h`            | Minute        | 60     |
| `24h` (default) | 15 minutes    | 96     |
| `7d`            | Hour          | 168    |
| `30d`           | 6 hours       | 120    |

Every period of the range has its point, the ones without activity too; the last one is the period
in progress, with what happened up to this moment.

```json
{
  "bucket": null,
  "range": "24h",
  "step_seconds": 900,
  "points": [
    {
      "start": "2026-12-01T21:30:00.000Z",
      "uploads": 31,
      "bytes_in": 412316860,
      "downloads": 58,
      "bytes_out": 96468992,
      "deletes": 4,
      "requests": 436,
      "errors": 2
    }
  ],
  "totals": {
    "uploads": 2140,
    "bytes_in": 19756849562,
    "downloads": 5310,
    "bytes_out": 6657199308,
    "deletes": 312,
    "requests": 41800,
    "errors": 14
  },
  "storage": {
    "objects": 48210,
    "size_bytes": 198212741530,
    "buckets": 5,
    "largest": [{"name": "backups", "objects": 3210, "size_bytes": 130352250880}],
    "pending_uploads": 3
  }
}
```

`errors` are the responses 4xx and 5xx, `uploads` and `downloads` count objects (and zips), and
`deletes` objects. `storage` is what is stored now: with a `bucket`, only its objects and size, and
`largest` is empty; without it, the 5 biggest buckets. `pending_uploads` are the multipart uploads
neither completed nor aborted.

An unknown `range` is a `400` (`stats.invalidRange`) and a `bucket` that doesn't exist a `404`
(`NoSuchBucket`).

---

# S3 API

What any S3 client does. The examples send the console's token and `Accept: application/json`; an
S3 client signs with SigV4 instead and gets the XML documents of S3 (shown for some of them). The
full list of operations is in the [README](../README.md#what-it-supports).

## Buckets

### List buckets

```http
GET /
```

```json
[
  {
    "name": "photos",
    "object_count": 0,
    "size_bytes": 0,
    "creation_date": "2026-10-11T02:37:29.000Z",
    "last_modified": null,
    "description": "Photos of the 2026 trip",
    "color": 4290909806
  }
]
```

The same, as an S3 client sees it:

```xml
<?xml version="1.0" encoding="UTF-8"?>
<ListAllMyBucketsResult xmlns="http://s3.amazonaws.com/doc/2006-03-01/">
  <Owner>
    <ID>feather-io</ID>
    <DisplayName>feather-io</DisplayName>
  </Owner>
  <Buckets>
    <Bucket>
      <Name>photos</Name>
      <Description>Photos of the 2026 trip</Description>
      <Color>4290909806</Color>
      <CreationDate>2026-10-11T02:37:29.000Z</CreationDate>
      <ObjectCount>0</ObjectCount>
      <Size>0</Size>
    </Bucket>
  </Buckets>
</ListAllMyBucketsResult>
```

An access key only sees its own buckets.

The list comes in the manual order of the console (see below). `?sort=` sorts it by `position` (that
order, the default), `name`, `objects`, `size` or `created_at`, and `order=` is `asc` (the default)
or `desc`; ties go by name. Anything else is `400 InvalidArgument`.

```http
GET /?sort=size&order=desc
```

### Create a bucket

```http
PUT /photos
Content-Type: application/json

{"description": "Photos of the 2026 trip", "color": 4290909806}
```

```http
HTTP/1.1 200 OK
Location: /photos
```

The body is optional (S3 clients send none, or an XML `CreateBucketConfiguration`). The name follows
the S3 rules; otherwise:

```json
{"code": "InvalidBucketName", "resource": "Bad_Name", "type": "about:blank", "title": "Bad Request", "status": 400, "detail": "The bucket name \"Bad_Name\" is not valid.", "instance": "/Bad_Name"}
```

### Delete a bucket

```http
DELETE /photos
```

`204`, only when it is empty (`409 BucketNotEmpty` otherwise). It also deletes its metadata, rules
and pending uploads.

## Objects

### List objects

```http
GET /photos?prefix=2026/&delimiter=/&max-keys=25
```

```json
{
  "name": "photos",
  "prefix": "2026/",
  "delimiter": "/",
  "max_keys": 25,
  "key_count": 1,
  "continuation_token": null,
  "is_truncated": false,
  "next_continuation_token": null,
  "total_keys": 1,
  "contents": [
    {
      "key": "2026/beach.jpg",
      "size_bytes": 6,
      "last_modified": "2026-10-11T02:38:17.214390Z",
      "etag": "b1946ac92492d2347c6235b4d2611184"
    }
  ],
  "common_prefixes": []
}
```

With `delimiter=/` only the level of the prefix is listed, and subfolders come as
`common_prefixes` (`"2026/"`). Pages hold up to `max-keys` (at most 1000); the next one is asked for
with `continuation-token=<next_continuation_token>`. S3 clients get `ListBucketResult`: V2 with
`list-type=2`, V1 otherwise, and `encoding-type=url` is honoured.

#### Search, filter and sort a folder

The console searches a folder with more parameters on the same request (S3 clients never send
them). With any of them the answer is the level of `prefix` (its objects and its folders, as with
`delimiter=/`), folders first:

```
GET /photos?prefix=2026/&search=beach&type=image,video&size=small&date=last_7_days&sort=size&order=desc&max-keys=25&offset=25
```

| Parameter | Values                                                         | What it does                                                      |
|-----------|----------------------------------------------------------------|-------------------------------------------------------------------|
| `search`  | A text                                                         | Names that contain it (of objects and folders), whatever the case |
| `type`    | `image`, `video`, `audio`, `document`, `archive`, `other`      | By the extension of the name; `other` is the rest                 |
| `size`    | `small` (under 1 MiB), `medium` (1 to 100 MiB), `large` (over) | By the size of the object                                         |
| `date`    | `last_24_hours`, `last_7_days`, `last_30_days`, `older`        | By the age of the last modification                               |
| `sort`    | `name` (default), `size`, `modified`                           | The order of the objects; `order=asc` (default) or `desc`         |
| `offset`  | An integer, 0 by default                                       | Entries to skip: the page is the `max-keys` after them            |

`type`, `size` and `date` take several options separated by commas: one of them is enough, and
every filter given must match. Folders have no type, size or date, so any of the three leaves them
out. The answer has `total_keys` and `is_truncated`, and no continuation token: the next page is
the next `offset`. An unknown value is `400 InvalidArgument`. Only the folder of `prefix` is
searched, not the ones inside it.

### Upload

```http
PUT /photos/2026/beach.jpg
Content-Type: image/jpeg

<bytes>
```

```http
HTTP/1.1 200 OK
ETag: "b1946ac92492d2347c6235b4d2611184"
```

The body is streamed to disk. `Content-Type`, `Content-Disposition`, `Cache-Control`, `x-amz-meta-*`
and the other headers S3 stores are kept and sent back on download. Up to `MAX_OBJECT_SIZE` (5 GiB by
default); bigger files go [in parts](#multipart-upload).

A key ending in `/` without a body creates an empty folder:

```http
PUT /photos/empty/
```

On disk a key and a folder can't share a name, as they can in S3: uploading `photos/2026` while
`photos/2026/` holds objects, or `photos/2026/beach.jpg/x` under the object `beach.jpg`, answers
`409 KeyConflict` (and the same for a copy or a multipart upload).

### Download

```http
GET /photos/2026/beach.jpg
Range: bytes=0-1
```

```http
HTTP/1.1 206 Partial Content
Content-Range: bytes 0-1/6
Content-Length: 2
```

Without `Range`, `200` with the whole object. With `If-None-Match` (the `ETag`) or
`If-Modified-Since` the client already has, `304 Not Modified`; a failed `If-Match` or
`If-Unmodified-Since` is `412 PreconditionFailed`. `HEAD` gives only the headers (what the details of the
console show):

```http
HTTP/1.1 200 OK
Content-Type: image/jpeg
Content-Length: 6
ETag: "b1946ac92492d2347c6235b4d2611184"
Last-Modified: Sun, 11 Oct 2026 02:37:30 GMT
Accept-Ranges: bytes
```

### Copy (rename and move)

```http
PUT /photos/2026/copy.jpg
x-amz-copy-source: /photos/2026/beach.jpg
```

```json
{
  "key": "2026/copy.jpg",
  "size_bytes": 6,
  "last_modified": "2026-10-11T02:38:17.214390Z",
  "etag": "b1946ac92492d2347c6235b4d2611184"
}
```

The console renames and moves with a copy followed by a delete. The `x-amz-copy-source-if-*`
conditions and `x-amz-metadata-directive: REPLACE` work as in S3.

### Delete one

```http
DELETE /photos/2026/beach.jpg
```

`204`, also when the key doesn't exist (as in S3).

### Delete many

```http
POST /photos?delete
Content-Type: application/json

{"objects": [{"key": "notes.txt"}, {"key": "2026/copy.jpg"}]}
```

```json
{"deleted": [{"key": "notes.txt"}, {"key": "2026/copy.jpg"}], "errors": []}
```

Up to 1000 keys; `"quiet": true` leaves out the deleted ones. A body without `objects` is a `400`
naming the field. S3 clients send the XML `<Delete>` document.

## Multipart upload

How the console uploads files over 16 MiB (in 8 MiB parts). Every part but the last must be at least
5 MiB.

1. Start it:

   ```http
   POST /photos/big.bin?uploads
   ```

   ```json
   {"bucket": "photos", "key": "big.bin", "upload_id": "d5769edd9402635507728e668d0eb391", "initiated": "2026-10-11T02:37:37.231255Z"}
   ```

2. Upload each part; its `ETag` is needed to complete:

   ```http
   PUT /photos/big.bin?partNumber=1&uploadId=d5769edd9402635507728e668d0eb391

   <bytes of the part>
   ```

   ```http
   HTTP/1.1 200 OK
   ETag: "b1946ac92492d2347c6235b4d2611184"
   ```

3. Complete it, with the parts in order:

   ```http
   POST /photos/big.bin?uploadId=d5769edd9402635507728e668d0eb391
   Content-Type: application/json

   {"parts": [{"part_number": 1, "etag": "\"b1946ac92492d2347c6235b4d2611184\""}]}
   ```

   ```json
   {"bucket": "photos", "key": "big.bin", "etag": "6a6d8d4533507d490ab007dfe8314ab7-1", "size_bytes": 6}
   ```

To give up, `DELETE /photos/big.bin?uploadId=…` deletes the parts; an upload left pending more than
7 days is aborted by the service itself. S3 clients can also list the
parts (`GET ?uploadId=`) and the pending uploads (`GET /photos?uploads`), and copy a part from
another object (`x-amz-copy-source` on the part).
