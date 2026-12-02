<p align="center"><img src="docs/design/brand/icon.svg" width="128" alt="Feather IO"></p>

# Feather IO

A lightweight, self-hosted storage server compatible with Amazon S3, with a web console to manage
it. One small process (a 24 MB Docker image, ~12 MiB of memory at start) that keeps buckets as
folders on a disk and their metadata in SQLite, next to them.

Point the AWS CLI, rclone, s3cmd, mc or any AWS/MinIO SDK at it and they work as against S3; use
the console to browse, upload and share files, manage buckets, open prefixes to anonymous access
and create access keys per bucket.

![The object browser of the console](docs/design/screens/12-objects-list.png)

- **`service/`**: the S3-compatible server, in Dart, on [Winter](https://pub.dev/packages/winter).
  It serves the S3 API and an admin API for the console (JSON, documented with OpenAPI).
- **`console/`**: the web console, in Flutter Web. It only talks to the service over HTTP.

> **Status: stable (`1.4.0`).** Everything below works and is tested against real S3 clients; from
> here on, a breaking change of the S3 API needs a new major version. The admin API is the console's:
> it may change with the console in a minor version (both are released together), and the changelog
> says what changes for anyone else calling it.

## Why Feather IO

> ### Where it comes from
>
> - **MinIO stopped being an open option.** It was the usual answer for self-hosted S3, until it
>   stopped publishing its open-source images and binaries. The alternatives didn't fit either:
>   [Garage](https://garagehq.deuxfleurs.fr/) and others are hard to set up, have no web console, or
>   take a lot of resources.
> - **Hosting is paid by the megabyte.** MinIO, SeaweedFS and the like are heavy services: in the
>   [benchmarks](service/tool/benchmark/RESULTS.md) MinIO starts at ~120 MiB and passes 300 MiB as
>   soon as it gets traffic. On a small VPS or a platform that bills memory, every megabyte counts.
> - **Most of them are built for a scale small projects never reach**, with a thousand options to
>   match. Feather IO goes the other way: it is made for small and medium projects. It doesn't break
>   under load, but huge volumes are not who it is for.
>
> ### What it is today
>
> An S3-compatible storage that is easy to deploy and to use, with a web console and every basic
> feature (see below), in one process that starts with **~12 MiB of memory** and a 24 MB Docker
> image.
>
> ### Where it's going
>
> More robust, with more features, and a project people can trust: it runs in the infrastructure of
> its author's own projects, so it will keep being maintained, and it will stay open source (Apache
> 2.0): what happened to MinIO won't happen here. Always keeping its core: **easy to use and to
> deploy, and very lightweight.**

## What it supports

|                |                                                                                                                                                                                                                                                             |
|----------------|-------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------|
| **Buckets**    | Create, list, delete, empty; description and color for the console; statistics                                                                                                                                                                              |
| **Objects**    | Upload (streamed to disk, up to `MAX_OBJECT_SIZE`, 5 GiB by default), download with `Range`, `HEAD`, copy (with `x-amz-copy-source-if-*`), delete one or up to 1000, folders, stored headers (`Content-Type`, `Cache-Control`, `x-amz-meta-*`…), real ETags |
| **Listings**   | ListObjects V1 and V2, prefix and delimiter, paging, `encoding-type=url`                                                                                                                                                                                    |
| **Multipart**  | Create, upload parts (also by copy), complete, abort, list parts and uploads                                                                                                                                                                                |
| **Signatures** | AWS SigV4 in the header or in the query (presigned URLs up to 7 days), `aws-chunked` bodies, clock skew and body sha256 checks                                                                                                                              |
| **Access**     | The root key, managed access keys (read, write or both, per bucket or on every bucket, with expiry), anonymous access per prefix or pattern                                                                                                                 |
| **Console**    | An overview of what the service is doing (live, and the last hour to 30 days, per bucket), object browser (list and grid, previews, drag & drop, a background transfer queue), buckets, anonymous rules, access keys, share links; English and Spanish      |
| **Operations** | Health check, structured logs (JSON), a rate limit per IP, login throttling, graceful shutdown, OpenAPI for the admin API                                                                                                                                   |

Tested with real clients in Docker (`service/tool/s3_compat/`): **AWS CLI v2 34/34**, **rclone
19/19**, and the 15 suites of [MinIO Mint](https://github.com/minio/mint) (AWS SDKs for Java, PHP
and Ruby, MinIO SDKs for Go, Java, JS and Python, s3cmd, mc), whose only failures are features out
of scope. The last full run is in
[`service/tool/s3_compat/RESULTS.md`](service/tool/s3_compat/RESULTS.md).

**What it doesn't do (by design, or not yet):** a single node, no replication nor erasure coding;
no versioning, object lock, bucket policies, tags, notifications, S3 Select nor POST policy
uploads; no SigV2. The unimplemented subresources answer `501 NotImplemented`. It serves HTTP:
put a proxy in front for TLS.

## Run it

### With Docker Compose

From the root of the repo, with the four secrets in the environment of the shell (or in a `.env`
file, see [`.env.example`](.env.example)):

```bash
FEATHER_ACCESS=feather-access FEATHER_SECRET=feather-secret-key \
JWT_SECRET=$(openssl rand -hex 32) KEYS_ENCRYPTION_SECRET=$(openssl rand -hex 32) \
docker compose up -d
```

- Console: <http://localhost:8081>, log in with `FEATHER_ACCESS` / `FEATHER_SECRET`.
- S3 API: <http://localhost:8080>.
- Objects and database live in the `feather-data` volume.

Keep `KEYS_ENCRYPTION_SECRET`: the secrets of the access keys are encrypted with it, and changing it
makes them unreadable.

### With Docker, one image at a time

What a cloud platform does (Cloud Run, ECS, Kubernetes…): each image reads its configuration from
the environment when it starts. Each release publishes both, for amd64 and arm64, on GitHub's
registry: `ghcr.io/root-101/feather-io:<version>` and `ghcr.io/root-101/feather-io-console:<version>`
(`latest` is the last stable one).

```bash
docker run -p 8080:8080 -v feather-data:/data \
  -e FEATHER_ACCESS=… -e FEATHER_SECRET=… -e JWT_SECRET=… -e KEYS_ENCRYPTION_SECRET=… \
  ghcr.io/root-101/feather-io:1.4.0

docker run -p 8081:80 -e SERVICE_URL=https://<the service as the browser sees it> \
  ghcr.io/root-101/feather-io-console:1.4.0
```

To build them from the repo instead, with the names `docker-compose.yml` uses:

```bash
docker build -t ghcr.io/root-101/feather-io:1.4.0 service
docker build -t ghcr.io/root-101/feather-io-console:1.4.0 console
```

### Locally

Both packages pin their Flutter/Dart version with [FVM](https://fvm.app) (`.fvmrc`).

```bash
# Service, on port 8080
cd service
fvm dart pub get
FEATHER_ACCESS=access FEATHER_SECRET=secret JWT_SECRET=some-jwt-secret \
KEYS_ENCRYPTION_SECRET=some-keys-secret STORAGE_VOLUME_PATH=./uploads_local \
fvm dart run lib/main.dart

# Console, on port 8081 (it reads web/env.js: SERVICE_URL and ADMIN_PREFIX)
cd console
echo "window.env = { SERVICE_URL: 'http://localhost:8080', ADMIN_PREFIX: '_admin' };" > web/env.js
fvm flutter pub get
fvm flutter run -d chrome --web-port=8081
```

Every variable (rate limits, `PUBLIC_URL`, `TRUSTED_PROXIES`, logs…) is in
[`service/README.md`](service/README.md#env), together with the health check and how to
back up the volume.

## Configure an S3 client

Any client works with: the service URL as the endpoint, **path-style** addressing, region
`us-east-1`, and either the root key (`FEATHER_ACCESS` / `FEATHER_SECRET`) or an access key created
in the console.

```ini
# ~/.aws/config
[profile feather]
region = us-east-1
endpoint_url = http://localhost:8080
s3 =
  addressing_style = path
```

```bash
AWS_ACCESS_KEY_ID=feather-access AWS_SECRET_ACCESS_KEY=feather-secret-key \
  aws --profile feather s3 sync ./photos s3://photos
```

```ini
# rclone.conf
[feather]
type = s3
provider = Other
access_key_id = feather-access
secret_access_key = feather-secret-key
endpoint = http://localhost:8080
region = us-east-1
force_path_style = true
```

```bash
mc alias set feather http://localhost:8080 feather-access feather-secret-key
```

More clients (boto3), the endpoints and the permissions are in
[`service/README.md`](service/README.md).

## The console

|                                                              |                                                        |
|--------------------------------------------------------------|--------------------------------------------------------|
| ![Bucket details](docs/design/screens/25-bucket-general.png) | ![Access keys](docs/design/screens/31-access-keys.png) |
| Buckets: details, anonymous access rules and the danger zone | Access keys per bucket, shown once, with expiry        |

![The overview of the console](docs/design/screens/04-overview.png)

The overview is where the console opens: what the service is doing now, refreshed every 2 seconds,
and what it did in the last hour, day, week or month, for every bucket or for one.

![Background transfers](docs/design/screens/24-transfers.png)

Uploads and downloads run in the background, across folders and buckets; files over 16 MiB go in
parts.

Every screen, its URL and what it does: [`docs/console.md`](docs/console.md). The whole design, as
a PDF and images: [`docs/design/`](docs/design/README.md).

## Documentation

- [`service/README.md`](service/README.md): configuration, endpoints, Docker, health check, backups.
- [`console/README.md`](console/README.md): configuration and Docker image of the console.
- [`docs/api.md`](docs/api.md): the HTTP API with real requests and responses (admin and S3).
- [`docs/console.md`](docs/console.md): a tour of the console, screen by screen, and
  [`docs/design/`](docs/design/README.md), its design as a PDF and images.
- [`docs/brand.md`](docs/brand.md): the icon, its colors and type, and the presentation images
  (files in [`docs/design/brand/`](docs/design/brand)).
- [`DECISIONS.md`](DECISIONS.md): the non-obvious design decisions (rate limits, SigV4, access
  keys, anonymous access…) and the data behind them.
- [`ROADMAP.md`](ROADMAP.md): where it stands and what comes next.
- [`CONTRIBUTING.md`](CONTRIBUTING.md) and [`SECURITY.md`](SECURITY.md).

## License

[Apache License 2.0](LICENSE).
