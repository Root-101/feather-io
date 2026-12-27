# Changelog

## 1.4.1 (2026-12-26)

- No changes; released with the service's upgrade to Winter `1.1.0`.

## 1.4.0 (2026-12-01)

- *Overview*, a new section and the home of the console (`/`, the first of the rail; after logging
  in it opens there): the uploads and downloads in progress and what comes in, goes out and is
  asked now, each with its last 5 minutes, refreshed every 2 seconds while the section is shown and
  the tab is visible (a badge says *Live* or *No connection*).
- *Overview*: the totals of the last hour, 24 hours, 7 or 30 days (uploaded, downloaded, deleted,
  errors) and a chart of what was uploaded and downloaded, with the values of the period under the
  pointer; the recent changes of the storage with who made them (a row opens its folder in the
  browser); what is stored, with the biggest buckets; and the version, uptime, memory and database
  of the service.
- *Overview*: a selector filters everything by one bucket; the bucket and the range go in the URL
  (`/?bucket=&range=`). While it loads, the panels show a skeleton of their content.
- An address that is none of the console's shows a *Page not found* screen with the address asked
  for and a button to the overview, instead of the router's default page, whose button went to an
  address that didn't exist.

## 1.3.0 (2026-12-01)

- Browser: the search and the filters of a folder are applied by the service to the whole folder
  (they looked only at the pages already loaded), folders included in the search. The footer no
  longer warns about it.
- Browser: clicking the *Name*, *Size* or *Last modified* header of the object list sorts the
  folder by it, ascending, then descending, then back to the order of the listing.
- Browser: the search, the filters and the order go in the URL
  (`&search=&type=&size=&date=&sort=&order=`) and stay while moving inside the bucket.
- *Buckets* section: each bucket has a handle at its end to drag it to another place; that order is
  the one of the whole console (hidden while the list is searched). The dragged bucket keeps its
  rounded corners and stays where it is dropped while the order is saved.
- Browser: clicking a header of the bucket table (name, objects, size, created) sorts by it,
  ascending, then descending, then back to the manual order; the service sorts the list, and the
  sort goes in the URL (`?sort=size&order=desc`), so a link or the back button keeps it.

## 1.2.0 (2026-11-24)

- Flutter 3.50.1 and every dependency on its latest version, pinned exactly; uploads read files
  through `UploadFile` (`cross_file` 0.4 and `desktop_drop` 0.9 changed their API).
- The rail opens and closes with a notch on its edge, under the Feather IO icon, which shows the
  name too when the rail is open (instead of the hamburger button).
- Dialogs close when the location changes; the eye button of a secret and the key of an object are
  labeled for screen readers.
- Errors show in the chosen language (network errors included) with the service's `detail`, and
  carry the service's `code`; the language goes to the service in `Accept-Language`.
- If the console can't start (no service, a broken `env.js`), it shows what happened and a button to
  try again instead of staying on the splash.
- The login reads `expire_at` as an ISO 8601 date (service 1.2.0).
- Internal, following the Flutter app standard (as Maple and Dumpling): `i18n/` with `AppIntl`,
  `design_system/` in `tokens/`, `theme/`, `icons/` and `components/`, the state names of the
  standard with every cubit on the event bus, a navigator for every screen, drawer and dialog,
  `app.toast`, one model per file.

## 1.1.1 (2026-11-06)

- The success notices of the dialogs that close themselves (rename, move, create bucket, anonymous
  rule or access key) failed in the release build and never showed: they pass `app.context`, the
  root navigator itself, and `Overlay.of(context, rootOverlay: true)` found no overlay above it.
  `SnackBarAdapter` now takes the overlay of the root navigator.

## 1.1.0 (2026-11-06)

- Until the user picks a language, the console uses the browser's: Spanish when it is Spanish (any
  region), English otherwise. Before, it always started in English. The language selector shows it
  selected, and the Flutter splash follows the same rule as the one of `index.html`.
- The image is published on each release as `ghcr.io/root-101/feather-io-console:<version>`, for
  amd64 and arm64. Its web files are built once, on the builder's platform
  (`FROM --platform=$BUILDPLATFORM`), not emulated per arch.

## 1.0.2 (2026-10-31)

- No changes; released with the new changelog at the root of the repository.

## 1.0.1 (2026-10-31)

- No changes; released with the fix of the service.

## 1.0.0 (2026-10-31)

The first stable version: object browser (list and grid, previews, drag & drop, a background
transfer queue), *Buckets* and *Access keys* sections, anonymous rules, share links, English and
Spanish.

- Text is no longer selectable with the mouse.
- The rows of the bucket and object tables show the hand cursor and underline the name under the
  mouse, like a link.
- Clicking an object opens its details (before, only folders did something).
- A right click on a bucket or an object opens its menu (the one of the three dots) at the cursor;
  the browser's own context menu is disabled.

## 1.0.0-rc.7 (2026-10-25)

- New login: the brand next to the form over the dot grid (stacked in narrow windows), a hint with
  the variables that hold the keys, the language selector and a credit to Root101.
- The splash is the same as the one of `index.html`.
- The texts are slang YAML files grouped by feature (`lib/l10n/*.i18n.yaml`), like the service's,
  instead of `gen-l10n` ARB files; a text missing in Spanish no longer compiles.

## 1.0.0-rc.6 (2026-10-22)

- The preview opens images, video, audio and PDF as they are, and text, HTML, SVG and other markup
  as plain text: an uploaded page opened as a `blob:` of the console could run script next to the
  session. Anything else is downloaded.
- nginx sends a Content-Security-Policy (only the build's scripts), `X-Content-Type-Options`,
  `X-Frame-Options` and `Referrer-Policy`. The inline scripts of `index.html` moved to
  `splash.js`, and the build serves CanvasKit itself instead of Google's CDN.
- Object keys are encoded in the URLs: a `#` or `%` in a name pointed to another object.
- Opening a big folder and then a small one no longer shows the big one under the small one's URL.
- The help of the anonymous rule form says that a pattern only opens listings if it ends in `*`.
- Removed the unused SigV4 signer; `pubspec.lock` is committed.

## 1.0.0-rc.5 (2026-10-19)

- No changes; released with the service's upgrade to Winter `1.0.0-rc.3`.

## 1.0.0-rc.4 (2026-10-15)

- The details of an SVG object show its preview. It was downloaded but drawn as a raster image,
  which can't decode SVG, so the box stayed empty (#1). An image that can't be decoded shows the
  object icon instead of a blank box.

## 1.0.0-rc.3 (2026-10-13)

- Uploads send the `Content-Type` of the file's extension (`application/octet-stream` when
  unknown). They sent the JSON default of the HTTP client, which the service stores as the
  object's, so previews, public links and presigned URLs showed images as text. Objects uploaded
  before keep `application/json` until they are uploaded again.

## 1.0.0-rc.2 (2026-10-11)

- `GET /health` in nginx, for the orchestrator and the image's `HEALTHCHECK`; it never asks the
  service.

## 1.0.0-rc.1 (2026-10-10)

First release candidate of the web console.

- **Browser**: buckets and folders in list or grid view, paging, search and filters by type, size
  and date, previews, details, create folders, rename and move, delete, share links (1 hour, 1 day
  or 7 days) and zip downloads. The bucket, folder and view live in the URL.
- **Transfers**: uploads (drag & drop, multipart over 16 MiB) and downloads in a background queue
  that keeps going across folders, buckets and sections, with progress, cancel and retry.
- **Buckets**: create, edit (description and color), details and statistics, anonymous access rules,
  empty and delete.
- **Access keys**: create keys per bucket or for every bucket with an expiry, enable and disable,
  regenerate the secret (shown once).
- Session kept across reloads, the browser's password manager at login, English and Spanish, and a
  Docker image on nginx configured from the container's environment.
- The Feather IO icon ([`docs/brand.md`](../docs/brand.md)) as favicon, web icons and on the
  splash.
