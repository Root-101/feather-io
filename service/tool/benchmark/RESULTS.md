# Performance results

Run on **2026-12-01** on commit `8537200` (`feature/overview`) with uncommitted changes, on Windows 11 with Docker Desktop: the service runs from its own image (`docker build -t feather-io service/`, AOT on a Linux container, data in a Docker volume) and [warp](https://github.com/minio/warp) runs in another container of the same network. Generated with `service/tool/benchmark/report.py`; to repeat it, see the README of this folder.

**feather-io is a lightweight storage**: a bucket of a thousand objects is already a big one for it. These numbers say how it behaves within that size, where its limits are, and what would move them; they are not a goal of competing with storage built for millions of objects. MinIO (`elestio/minio:latest`) runs the same scenarios on the same machine as a reference of a server built for that.

The general rate limit is off in every scenario (`RATE_LIMIT_REQUESTS=0`) except in [the limited one](#4-with-the-default-rate-limit), so the numbers are the server's.

## Summary

- **Within its size, it is fast and light.** Every operation answers in milliseconds, whatever the bucket holds: a listing page in ~3–8 ms, a HEAD in ~2 ms, a GET of 1 MiB in ~12 ms. The process starts with **15 MiB** of memory and its peak in the whole run was **496 MiB**, against MinIO's 122 MiB and 1.4 GiB.
- **Small uploads and a single client beat MinIO; many clients and big objects don't.** 990 PUTs/s of 1 KiB (MinIO 911) and 113 vs 59 MiB/s with one client; with 8 and 32 clients of 1 MiB objects 129 and 132 MiB/s against 238 and 205. A big single upload is the weakest case: a PUT of 16 MiB reaches 138 MiB/s against 409, and multipart 115 against 294. The service serves every request from one isolate, so more clients don't add throughput. MinIO's numbers move a lot between runs on this machine (364, 726, 439 and 409 MiB/s for that PUT in four runs, 480 and 294 for multipart in the last two), feather-io's much less. In this run the whole machine was ~10–20% slower than in the one before, for both.
- **Reads carry a fixed cost per request**: 2346 GETs/s of 1 KiB against 4954 (2x), and about half of the throughput with 1 MiB objects (575 vs 1088 MiB/s). Each GET checks the file's size and date; the row of the object is kept in memory.
- **Listings and the bucket list read the database, not the volume.** A page is a query from the last key of the previous one, so it costs the same whatever the folder holds: 7 ms with 1000 objects, 8 ms with 10 000 (MinIO 11 and 31 ms), and 11 ms in a flat bucket of 10 000 objects listed from its root (14 ms with the delimiter `/`), which is listed whole in 1.6 s. ListBuckets adds up the rows of each bucket: 24 ms with 16 000 objects in total.
- **The default rate limit (2000 requests/min per IP) caps one machine at ~33 requests/s.** With 8 clients sharing an IP, 106 requests failed in a minute even after the SDK retries. It is the emergency brake it was designed to be (`DECISIONS.md` §2), not a throttle: a bulk load from one machine needs it raised.

## What changed

The first run found the bottlenecks; these are the numbers of the same scenarios before and after each change.

| Change                                                                                                 | Scenario                                                   |               Before |                 After |
|--------------------------------------------------------------------------------------------------------|------------------------------------------------------------|---------------------:|----------------------:|
| SQLite in WAL mode with `synchronous=NORMAL`                                                           | PUT of 1 KiB, 8 clients                                    |            189 ops/s |            2037 ops/s |
|                                                                                                        | PUT of 1 MiB with 1 / 8 / 32 clients                       | 73 / 130 / 106 MiB/s | 108 / 159 / 136 MiB/s |
|                                                                                                        | PUT of 16 MiB, 8 clients                                   |            113 MiB/s |             147 MiB/s |
|                                                                                                        | Mixed load, 8 clients                                      |            420 ops/s |             518 ops/s |
| Listings walk only the folder of the prefix and `stat` only the page                                   | A page in a bucket of 1000 / 10 000 objects                |          57 / 507 ms |            25 / 67 ms |
|                                                                                                        | A page of a flat bucket of 10 000 objects (from its root)  |              ~500 ms |                ~50 ms |
| Listings read `object_meta` instead of walking the folder                                              | A page in a bucket of 1000 / 10 000 objects                |           24 / 65 ms |              5 / 7 ms |
|                                                                                                        | A whole flat bucket of 10 000 objects (100 pages)          |                6.4 s |                 0.7 s |
| Bucket statistics from `object_meta` instead of walking every object                                   | ListBuckets with 6000 / 16 000 objects                     |         317 / 957 ms |             5 / 20 ms |
| One `stat` per read instead of `exists` + `stat`, and the rows of the objects read last kept in memory | GET of 1 KiB, 8 clients (3 runs of each image, alternated) |           2092 ops/s |            2592 ops/s |
|                                                                                                        | HEAD, 8 clients (the same runs)                            |           3384 ops/s |            4449 ops/s |
| An upload is written in blocks of 256 KiB, each hashed while the disk writes it                        | PUT of 1 MiB, 1 client (8 runs of each image, alternated)  |            109 MiB/s |             121 MiB/s |
|                                                                                                        | PUT of 16 MiB, 8 clients (3 runs of each)                  |            148 MiB/s |             147 MiB/s |

## 1. Objects

Throughput (MiB/s and operations per second) and latency of each request (median and 99th percentile).

| Scenario       | What it measures                                                                         |              feather-io |                     MinIO | feather p50 / p99 | MinIO p50 / p99 |
|----------------|------------------------------------------------------------------------------------------|------------------------:|--------------------------:|------------------:|----------------:|
| `put-1KiB`     | PutObject of 1 KiB, 8 clients: the cost of each request (md5, temp file, rename, SQLite) |               990 ops/s |                 911 ops/s |     6.4 / 21.2 ms |   7.8 / 16.8 ms |
| `put-1MiB`     | PutObject of 1 MiB, 8 clients                                                            |   129 MiB/s (129 ops/s) |     238 MiB/s (238 ops/s) |    57.2 / 91.2 ms |  31.6 / 50.8 ms |
| `put-16MiB`    | PutObject of 16 MiB, 8 clients: streaming to disk                                        |   138 MiB/s (8.6 ops/s) |    409 MiB/s (25.6 ops/s) |    915 / 1,102 ms |    299 / 394 ms |
| `get-1KiB`     | GetObject of 1 KiB, 8 clients, 1000 objects                                              | 2.3 MiB/s (2,346 ops/s) |   4.8 MiB/s (4,954 ops/s) |     3.4 / 11.9 ms |    1.3 / 5.4 ms |
| `get-1MiB`     | GetObject of 1 MiB, 8 clients, 200 objects                                               |   575 MiB/s (575 ops/s) | 1,088 MiB/s (1,088 ops/s) |    12.2 / 28.1 ms |   6.6 / 20.5 ms |
| `get-16MiB`    | GetObject of 16 MiB, 8 clients, 40 objects                                               |  911 MiB/s (56.9 ops/s) |   1,809 MiB/s (113 ops/s) |      134 / 186 ms |   74.2 / 119 ms |
| `put-1MiB-c1`  | PutObject of 1 MiB, 1 client                                                             |   113 MiB/s (113 ops/s) |   59.2 MiB/s (59.2 ops/s) |     8.3 / 22.2 ms |  15.3 / 38.2 ms |
| `put-1MiB-c32` | PutObject of 1 MiB, 32 clients                                                           |   132 MiB/s (132 ops/s) |     205 MiB/s (205 ops/s) |      235 / 375 ms |    140 / 260 ms |
| `stat`         | HeadObject, 8 clients, 1000 objects                                                      |             4,413 ops/s |               6,216 ops/s |      1.5 / 5.8 ms |    1.1 / 4.7 ms |
| `mixed`        | A mixed load (45% GET, 30% HEAD, 15% PUT, 10% DELETE) of 1 MiB, 8 clients                |   285 MiB/s (474 ops/s) |     473 MiB/s (788 ops/s) |                 — |               — |
| `multipart`    | Multipart uploads of 64 MiB (8 parts of 8 MiB), 2 uploads at once                        |  115 MiB/s (14.4 ops/s) |    294 MiB/s (36.8 ops/s) |      409 / 513 ms |    464 / 992 ms |

The mixed load, by operation (feather-io):

| Operation | ops/s |     p50 |     p99 |
|-----------|------:|--------:|--------:|
| GET       |   214 | 23.0 ms | 50.4 ms |
| STAT      |   142 |  3.5 ms | 11.8 ms |
| PUT       |  70.9 | 25.8 ms | 47.1 ms |
| DELETE    |  47.5 |  7.7 ms | 20.2 ms |

## 2. Listings and bucket size

A listing page is a query of the `object_meta` table from the last key of the previous page, so its cost does not grow with what the folder holds. ListBuckets adds up the rows of each bucket to give their counts and sizes: it is timed after each listing scenario, with every object stored so far.

Each warp client lists its own prefix of the bucket from start to end (N / 8 objects, by pages of 100 keys). The time of a page is the median time of that whole listing divided by its pages.

| Objects in the bucket | feather-io objects listed/s | MinIO objects listed/s | feather-io per page | MinIO per page |
|----------------------:|----------------------------:|-----------------------:|--------------------:|---------------:|
|                   100 |                      28,736 |                 36,146 |              2.8 ms |         2.4 ms |
|                 1,000 |                      69,189 |                 42,557 |              7.4 ms |        10.8 ms |
|                 5,000 |                      83,942 |                 39,440 |              8.1 ms |        16.7 ms |
|                10,000 |                      87,609 |                 31,839 |              8.4 ms |        30.9 ms |

The worst case, a flat bucket (every object at its root), listed by `list_flat.py` against feather-io (warp can't measure it):

| Objects at the root | One page with `/` | One page without delimiter |  The whole bucket |
|--------------------:|------------------:|---------------------------:|------------------:|
|              10,000 |           14.1 ms |                    10.7 ms | 1.6 s (100 pages) |

| Buckets | Objects in total | ListBuckets (average) |
|--------:|-----------------:|----------------------:|
|       2 |              104 |               10.6 ms |
|       3 |            1,104 |               11.0 ms |
|       4 |            6,104 |                8.7 ms |
|       5 |           16,104 |               24.3 ms |

## 3. Memory

The RSS of the server's process (what it takes from the machine), sampled every 2 s. The scenarios run one after the other on the same process, and a heap that grew is not given back at once, so the peak of the run is reached in one scenario and carried to the next.

| Server     | At start | With small objects (`put-1KiB`) |         Peak of the run |
|------------|---------:|--------------------------------:|------------------------:|
| feather-io | 15.2 MiB |                        72.8 MiB |   496 MiB (`list-5000`) |
| MinIO      |  122 MiB |                         327 MiB | 1,480 MiB (`list-1000`) |

## 4. With the default rate limit

A mixed load of 64 KiB objects from 8 clients for 60 s, with the default general limit (2000 requests per minute per IP). Every warp client shares one IP, as a backup tool on one machine would.

| Operation | ops/s | Errors |
|-----------|------:|-------:|
| DELETE    |   0.8 |     10 |
| GET       |   2.9 |     48 |
| PUT       |   0.5 |     17 |
| STAT      |   2.0 |     31 |
| Total     |   6.6 |    106 |

## 5. Limits

- **A search or a sort of a folder** (the console's `?search=&sort=`) reads every row under its prefix, the whole bucket from its root, to tell that level from what is deeper. Not measured yet; a `parent` column with an index would make it the level only.
- **Objects in the whole storage.** The reconciliation walks the volume when the service starts and once a day, in the background: about what ListBuckets cost before, ~0.06 ms per object (~1 s with 16 000, ~6 s with 100 000, by extrapolation). Files changed outside the service are not listed or counted until it runs.
- **Reads of small objects.** ~2300–2600 GETs/s of 1 KiB with 8 clients, about half of MinIO.
- **One core.** Every request is served by one isolate, so the service uses little more than one core whatever the machine has: big uploads from many clients stay at ~150–185 MiB/s in total.
- **One machine at a time.** With the default rate limit a client of many parallel workers on one IP gets `SlowDown` above 2000 requests/min.
- **Memory grows with concurrency and big objects and is not given back:** ~70 MiB with small objects, ~150 MiB with 1 MiB objects, ~400–500 MiB at the peak (multipart in one run, the listings after it in another). It is the Dart heap keeping what it reached; plan ~512 MiB for a container, more for one that takes this kind of load.

## 6. What would improve it

- **Big single uploads.** A PUT of 16 MiB with 8 clients stays at ~145–185 MiB/s (MinIO: 364, 726 and 439 in three runs). `tool/benchmark/profile_put.dart` times its steps: the md5 in Dart goes at ~220 MiB/s and the write to disk at ~230, and removing the `aws-chunked` framing costs nothing. They ran one after the other on pieces of ~24 KiB; now the disk writes a block of 256 KiB while it is hashed, which helps one client (+11%) and changes nothing with 8. With 8 clients the limit is the main isolate: the service uses ~1.25 of the 12 cores (one busy all the time, the rest is the disk), and an image without the md5 reaches ~235 MiB/s against ~150 in the same runs (3 of each, alternated) with that core still busy. So computing the md5 in other isolates would give half more at the very most, less the cost of handing them the blocks, and still a third of MinIO; going further means serving requests from several isolates, with the database, the queues by key and the rows in memory shared between them. Parked (`ROADMAP.md`): 150 MiB/s is already more than a 1 Gbit/s network carries. A client that signs the sha256 of the whole body is slower still: the sha256 in Dart goes at ~117 MiB/s.
- **Reads.** `tool/benchmark/profile_get.dart` times each step of a GET of 1 KiB: of its ~430 µs, ~200 are reading the file (open, read and close, three calls to the disk), ~110 the filters and the routing, ~50 checking the signature, and the access log adds ~60 at `LOG_LEVEL=info`. The row of the object no longer counts (it is kept in memory). Reading a small object in one call would cut the biggest part, against the rule that every payload flows as a stream.
- **The level of a folder by an index.** A `parent` column in `object_meta` would make the console's search and sort, and the total of a listing with a delimiter, read only the level asked for instead of everything under the prefix.
- **The rate limit for signed requests.** The limit exists against clients without credentials (`DECISIONS.md` §2); requests signed with a valid key, or with the JWT, could have a higher limit (or none), so a backup or a migration doesn't need the global one raised.
