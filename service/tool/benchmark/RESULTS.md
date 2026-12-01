# Performance results

Run on **2026-11-30** on commit `c792d29` (`feature/object_index`) with uncommitted changes, on Windows 11 with Docker Desktop: the service runs from its own image (`docker build -t feather-io service/`, AOT on a Linux container, data in a Docker volume) and [warp](https://github.com/minio/warp) runs in another container of the same network. Generated with `service/tool/benchmark/report.py`; to repeat it, see the README of this folder.

**feather-io is a lightweight storage**: a bucket of a thousand objects is already a big one for it. These numbers say how it behaves within that size, where its limits are, and what would move them; they are not a goal of competing with storage built for millions of objects. MinIO (`elestio/minio:latest`) runs the same scenarios on the same machine as a reference of a server built for that.

The general rate limit is off in every scenario (`RATE_LIMIT_REQUESTS=0`) except in [the limited one](#4-with-the-default-rate-limit), so the numbers are the server's.

## Summary

- **Within its size, it is fast and light.** Every operation answers in milliseconds, whatever the bucket holds: a listing page in ~5 ms, a HEAD in ~2 ms, a GET of 1 MiB in ~13 ms. The process starts with **13 MiB** of memory and its peak in the whole run was **421 MiB**, against MinIO's 124 MiB and 1.5 GiB.
- **Small uploads and a single client beat MinIO; many clients with 1 MiB objects don't.** Since SQLite runs in WAL mode: 1690 PUTs/s of 1 KiB (MinIO 1005) and 128 vs 82 MiB/s with one client; with 8 and 32 clients of 1 MiB objects 169 and 172 MiB/s against 305 and 270. A big single upload is the weakest case: a PUT of 16 MiB reaches 185 MiB/s against 726. MinIO's numbers move a lot between runs on this machine (364 MiB/s for that PUT on 2026-10-31; today it is behind in the mixed load, 265 vs 652 ops/s, and in multipart, 73 vs 150 MiB/s), feather-io's much less.
- **Reads carry a fixed cost per request**: 2355 GETs/s of 1 KiB against 6936 (2.9x), and about half of the throughput with 1 MiB objects (577 vs 1140 MiB/s). Each GET looks up the metadata in SQLite and checks the file's size and date.
- **Listings and the bucket list read the database, not the volume.** A page is a query from the last key of the previous one, so it costs the same whatever the folder holds: 5 ms with 1000 objects, 7 ms with 10 000 (MinIO 11 and 29 ms), and 10 ms in a flat bucket of 10 000 objects listed from its root (21 ms with the delimiter `/`), which is listed whole in 0.7 s. ListBuckets adds up the rows of each bucket: 20 ms with 16 000 objects in total.
- **The default rate limit (2000 requests/min per IP) caps one machine at ~33 requests/s.** With 8 clients sharing an IP, 105 requests failed in a minute even after the SDK retries. It is the emergency brake it was designed to be (`DECISIONS.md` §2), not a throttle: a bulk load from one machine needs it raised.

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

| Scenario       | What it measures                                                                         |               feather-io |                     MinIO | feather p50 / p99 |  MinIO p50 / p99 |
|----------------|------------------------------------------------------------------------------------------|-------------------------:|--------------------------:|------------------:|-----------------:|
| `put-1KiB`     | PutObject of 1 KiB, 8 clients: the cost of each request (md5, temp file, rename, SQLite) |  1.6 MiB/s (1,690 ops/s) |               1,005 ops/s |     4.0 / 16.0 ms |    6.8 / 13.5 ms |
| `put-1MiB`     | PutObject of 1 MiB, 8 clients                                                            |    169 MiB/s (169 ops/s) |     305 MiB/s (305 ops/s) |    44.1 / 78.7 ms |   27.7 / 50.5 ms |
| `put-16MiB`    | PutObject of 16 MiB, 8 clients: streaming to disk                                        |   185 MiB/s (11.5 ops/s) |    726 MiB/s (45.4 ops/s) |      699 / 781 ms |     171 / 226 ms |
| `get-1KiB`     | GetObject of 1 KiB, 8 clients, 1000 objects                                              |  2.3 MiB/s (2,355 ops/s) |   6.8 MiB/s (6,936 ops/s) |      3.3 / 7.2 ms |     1.6 / 9.1 ms |
| `get-1MiB`     | GetObject of 1 MiB, 8 clients, 200 objects                                               |    577 MiB/s (577 ops/s) | 1,140 MiB/s (1,140 ops/s) |    12.6 / 25.9 ms |    8.2 / 20.8 ms |
| `get-16MiB`    | GetObject of 16 MiB, 8 clients, 40 objects                                               | 1,109 MiB/s (69.3 ops/s) |   2,124 MiB/s (133 ops/s) |      107 / 179 ms |   59.0 / 90.2 ms |
| `put-1MiB-c1`  | PutObject of 1 MiB, 1 client                                                             |    128 MiB/s (128 ops/s) |   82.2 MiB/s (82.2 ops/s) |     7.4 / 17.2 ms |   11.1 / 20.4 ms |
| `put-1MiB-c32` | PutObject of 1 MiB, 32 clients                                                           |    172 MiB/s (172 ops/s) |     270 MiB/s (270 ops/s) |      177 / 240 ms |    96.9 / 449 ms |
| `stat`         | HeadObject, 8 clients, 1000 objects                                                      |              4,404 ops/s |               8,256 ops/s |      1.7 / 3.7 ms |     0.9 / 3.7 ms |
| `mixed`        | A mixed load (45% GET, 30% HEAD, 15% PUT, 10% DELETE) of 1 MiB, 8 clients                |    391 MiB/s (652 ops/s) |     159 MiB/s (265 ops/s) |                 — |                — |
| `multipart`    | Multipart uploads of 64 MiB (8 parts of 8 MiB), 2 uploads at once                        |   150 MiB/s (18.8 ops/s) |    73.2 MiB/s (9.2 ops/s) |      336 / 434 ms | 1,114 / 3,078 ms |

The mixed load, by operation (feather-io):

| Operation | ops/s |     p50 |     p99 |
|-----------|------:|--------:|--------:|
| GET       |   293 | 14.1 ms | 28.4 ms |
| STAT      |   195 |  3.0 ms |  8.1 ms |
| PUT       |  98.0 | 24.5 ms | 39.2 ms |
| DELETE    |  65.1 |  3.9 ms | 10.0 ms |

## 2. Listings and bucket size

A listing page is a query of the `object_meta` table from the last key of the previous page, so its cost does not grow with what the folder holds. ListBuckets adds up the rows of each bucket to give their counts and sizes: it is timed after each listing scenario, with every object stored so far.

Each warp client lists its own prefix of the bucket from start to end (N / 8 objects, by pages of 100 keys). The time of a page is the median time of that whole listing divided by its pages.

| Objects in the bucket | feather-io objects listed/s | MinIO objects listed/s | feather-io per page | MinIO per page |
|----------------------:|----------------------------:|-----------------------:|--------------------:|---------------:|
|                   100 |                      40,538 |                 35,887 |              3.6 ms |         2.4 ms |
|                 1,000 |                      97,010 |                 43,681 |              5.0 ms |        11.4 ms |
|                 5,000 |                     108,618 |                 46,983 |              6.3 ms |        13.9 ms |
|                10,000 |                     108,993 |                 36,486 |              6.7 ms |        29.0 ms |

The worst case, a flat bucket (every object at its root), listed by `list_flat.py` against feather-io (warp can't measure it):

| Objects at the root | One page with `/` | One page without delimiter |  The whole bucket |
|--------------------:|------------------:|---------------------------:|------------------:|
|              10,000 |           21.1 ms |                     9.6 ms | 0.7 s (100 pages) |

| Buckets | Objects in total | ListBuckets (average) |
|--------:|-----------------:|----------------------:|
|       2 |              104 |                3.6 ms |
|       3 |            1,104 |                7.0 ms |
|       4 |            6,104 |                5.3 ms |
|       5 |           16,104 |               19.9 ms |

## 3. Memory

The RSS of the server's process (what it takes from the machine), sampled every 2 s. The scenarios run one after the other on the same process, and a heap that grew is not given back at once, so the peak of the run is reached in one scenario and carried to the next.

| Server     | At start | With small objects (`put-1KiB`) |         Peak of the run |
|------------|---------:|--------------------------------:|------------------------:|
| feather-io | 13.4 MiB |                        67.5 MiB |   421 MiB (`multipart`) |
| MinIO      |  124 MiB |                         330 MiB | 1,462 MiB (`list-5000`) |

## 4. With the default rate limit

A mixed load of 64 KiB objects from 8 clients for 60 s, with the default general limit (2000 requests per minute per IP). Every warp client shares one IP, as a backup tool on one machine would.

| Operation | ops/s | Errors |
|-----------|------:|-------:|
| DELETE    |   0.7 |     10 |
| GET       |   3.5 |     49 |
| PUT       |   1.1 |     15 |
| STAT      |   2.4 |     31 |
| Total     |   7.7 |    105 |

## 5. Limits

- **A search or a sort of a folder** (the console's `?search=&sort=`) reads every row under its prefix, the whole bucket from its root, to tell that level from what is deeper. Not measured yet; a `parent` column with an index would make it the level only.
- **Objects in the whole storage.** The reconciliation walks the volume when the service starts and once a day, in the background: about what ListBuckets cost before, ~0.06 ms per object (~1 s with 16 000, ~6 s with 100 000, by extrapolation). Files changed outside the service are not listed or counted until it runs.
- **Reads of small objects.** ~2400 GETs/s of 1 KiB with 8 clients, about a third of MinIO.
- **One core.** Every request is served by one isolate, so the service uses little more than one core whatever the machine has: big uploads from many clients stay at ~150–185 MiB/s in total.
- **One machine at a time.** With the default rate limit a client of many parallel workers on one IP gets `SlowDown` above 2000 requests/min.
- **Memory grows with concurrency and big objects and is not given back:** ~70 MiB with small objects, ~150 MiB with 1 MiB objects, ~420 MiB at the peak (multipart). It is the Dart heap keeping what it reached; plan ~512 MiB for a container.

## 6. What would improve it

- **Big single uploads.** A PUT of 16 MiB with 8 clients stays at ~185 MiB/s (MinIO: 726 today, 364 a month ago). `tool/benchmark/profile_put.dart` times its steps: the md5 in Dart goes at ~220 MiB/s and the write to disk at ~230, and removing the `aws-chunked` framing costs nothing. They ran one after the other on pieces of ~24 KiB; now the disk writes a block of 256 KiB while it is hashed, which helps one client (+11%) and changes nothing with 8. With 8 clients the limit is the main isolate: the service uses ~1.25 of the 12 cores (one busy all the time, the rest is the disk), and an image without the md5 reaches ~235 MiB/s against ~150 in the same runs (3 of each, alternated) with that core still busy. So computing the md5 in other isolates would give half more at the very most, less the cost of handing them the blocks, and still a third of MinIO; going further means serving requests from several isolates, with the database, the queues by key and the rows in memory shared between them. Parked (`ROADMAP.md`): 150 MiB/s is already more than a 1 Gbit/s network carries. A client that signs the sha256 of the whole body is slower still: the sha256 in Dart goes at ~117 MiB/s.
- **Reads.** `tool/benchmark/profile_get.dart` times each step of a GET of 1 KiB: of its ~430 µs, ~200 are reading the file (open, read and close, three calls to the disk), ~110 the filters and the routing, ~50 checking the signature, and the access log adds ~60 at `LOG_LEVEL=info`. The row of the object no longer counts (it is kept in memory). Reading a small object in one call would cut the biggest part, against the rule that every payload flows as a stream.
- **The level of a folder by an index.** A `parent` column in `object_meta` would make the console's search and sort, and the total of a listing with a delimiter, read only the level asked for instead of everything under the prefix.
- **The rate limit for signed requests.** The limit exists against clients without credentials (`DECISIONS.md` §2); requests signed with a valid key, or with the JWT, could have a higher limit (or none), so a backup or a migration doesn't need the global one raised.
