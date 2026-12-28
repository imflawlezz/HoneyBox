# HoneyBase HTTP API 1.1.0

This guide describes the contract used by HoneyBox 2.0. For deployment and read-only checks, see [Run a library for HoneyBox](SELF_HOSTING.md).

The [OpenAPI 3.1 document](openapi.json) combines the server's `GET /openapi.json` export with typed admin responses, the required write header and binary media responses. It assigns distinct operation IDs to GET and HEAD so generators can handle both methods. All example IDs and names below are synthetic.

## Connection and compatibility

Use the server root as the base URL. Send `Accept: application/json` and use `Content-Type: application/json` for JSON bodies. Keys use `snake_case`. Media paths are relative to the server origin. Release dates are `YYYY-MM-DD`, timestamps are UTC ISO 8601.

Begin with `GET /api/health`. The response identifies the logical library, its contents and the features available on the current server.

```json
{
  "status": "ok",
  "version": "1.1.0",
  "library_id": "550e8400-e29b-41d4-a716-446655440000",
  "capabilities": [
    "albums_catalog",
    "albums_batch",
    "albums_facets",
    "animation_metadata",
    "display_images",
    "feed_cursor",
    "feed_filters",
    "scoped_search",
    "preview_collages",
    "content_version"
  ],
  "counts": {
    "authors": 12,
    "albums": 1450,
    "media": 11200,
    "works": 95,
    "characters": 420
  }
}
```

Keep the SQLite-backed `library_id` stable across restarts and addresses for the same library. Give independent libraries different IDs. When identity is unavailable, HoneyBox keeps media caches separate by origin.

Version 1.1 adds fields and routes. Clients should check `capabilities` before using each extension. Existing list routes such as `/api/authors`, `/api/works`, `/api/characters` and `/api/albums/random` still return top-level arrays.

## Browsing routes

| Method and path | Result |
| --- | --- |
| `GET /api/home` | Counts, artists and the recent, favorite, recently viewed and random collections |
| `GET /api/albums/random?limit=20` | Array of album cards. Use `exclude_ids` to skip specific albums. |
| `GET /api/albums/{id}` | Album details with ordered media items |
| `GET /api/authors` and `GET /api/authors/{id}` | Artist summaries and an artist profile |
| `GET /api/works` and `GET /api/works/{id}` | Works, characters and associated albums |
| `GET /api/characters` and `GET /api/characters/{id}` | Character summaries and details. The list accepts `work_id`. |
| `POST /api/albums/{id}/view` | Increment the view count and update `last_viewed_at`. Repeating the request records another view. |
| `POST /api/albums/{id}/favorite` | Set the album favorite flag. HoneyBox sends an explicit `is_favorite` boolean. |
| `POST /api/media/{id}/favorite` | Set or toggle a file favorite. HoneyBox's heart controls the album. |

When `preview_collages` is available, artist, work and character summaries can supply up to three distinct `preview_thumb_urls`. These are cover thumbnails from associated albums.

## Album catalog

`GET /api/albums` returns `items`, `next_cursor`, `has_more` and optional `facets`. Filters combine with AND. Request the first page without a cursor, then URL-encode the returned opaque cursor and send it with the same filters and sort. Stop when `has_more` is false. Changing a filter or sort starts a new query.

| Query parameter | Behavior |
| --- | --- |
| `limit` | Default 20, range 1–100. With `include=media_items` the maximum is 20. |
| `author_id`, `work_id`, `character_id` | Restrict by artist, work or character. Each album appears once. |
| `favorite` | Boolean. Omit for either state. |
| `year` | Release year from 1900 to 2100. |
| `media` | `all`, `photos` or `animated`. The photos filter requires a nonempty album with `has_motion=false`. The animated filter includes video or animated images. |
| `views` | `all`, `unseen` (zero), `watched` (at least one) or `frequent` (at least five). |
| `sort` | `newest` (default), `oldest`, `title`, `most_viewed` or `last_viewed`. Use ID to break ties. Missing dates sort last. Last viewed excludes records with no view timestamp. |
| `include` | `media_items` returns album details and skips empty albums. Omit to receive cards. |
| `include_facets` | `true` adds available release years after all filters except `year`. |

### Example page

```http
GET /api/albums?author_id=42&media=animated&views=unseen&year=2026&include=media_items&limit=10&include_facets=true
```

```json
{
  "items": [
    {
      "id": 101,
      "author_id": 42,
      "folder_name": "2026-05-12-sample-set",
      "title": "Sample Set",
      "release_date": "2026-05-12",
      "cover_media_id": 501,
      "cover_thumb_url": "/api/media/501/thumb",
      "media_count": 2,
      "has_video": false,
      "has_animated_images": true,
      "has_motion": true,
      "source_platform": "local",
      "source_post_id": null,
      "source_url": null,
      "is_favorite": false,
      "view_count": 0,
      "last_viewed_at": null,
      "author": {
        "id": 42,
        "slug": "example-artist",
        "name": "Example Artist",
        "avatar_url": "/api/authors/42/avatar"
      },
      "characters": [],
      "media_items": [
        {
          "id": 501,
          "filename": "01.png",
          "kind": "image",
          "mime_type": "image/png",
          "width": 3200,
          "height": 2400,
          "duration_sec": null,
          "size_bytes": 4820112,
          "sort_order": 1,
          "is_favorite": false,
          "is_animated": false,
          "content_version": "a1b2c3d4e5f60708",
          "thumb_url": "/api/media/501/thumb",
          "file_url": "/api/media/501/file",
          "display_url": "/api/media/501/display?v=a1b2c3d4e5f60708",
          "display_width": 2048,
          "display_height": 1536,
          "display_size_bytes": 384120
        },
        {
          "id": 502,
          "filename": "02.webp",
          "kind": "image",
          "mime_type": "image/webp",
          "width": 1080,
          "height": 1080,
          "duration_sec": null,
          "size_bytes": 1950400,
          "sort_order": 2,
          "is_favorite": false,
          "is_animated": true,
          "content_version": "9988776655443322",
          "thumb_url": "/api/media/502/thumb",
          "file_url": "/api/media/502/file",
          "display_url": null,
          "display_width": null,
          "display_height": null,
          "display_size_bytes": null
        }
      ]
    }
  ],
  "next_cursor": null,
  "has_more": false,
  "facets": {
    "years": [
      2026,
      2025,
      2024
    ]
  }
}
```

An `AlbumCard` contains the album metadata, author and character tags. `AlbumDetail` adds `media_items`. The order follows `sort_order`. Media IDs remain stable across pages.

### Batch lookup

`GET /api/albums/batch?ids=17,42,9` accepts up to 20 unique IDs. It returns album details in request order and lists unavailable IDs in `missing_ids`. Repeated IDs appear once. Empty, nonnumeric or oversized lists return `422`.

For example, when all three IDs are unavailable the response is

```json
{"items": [], "missing_ids": [17, 42, 9]}
```

## Feed and search

**Discovery feed.** Start with `GET /api/feed?limit=10`. On servers with `feed_cursor`, use `next_cursor` as `cursor` for subsequent requests. With `feed_filters` the feed accepts the catalog's artist, work, character, favorite, year, media and view filters. Keep those filters fixed. The server freezes the album order for a session, so viewing or liking an album does not reorder later pages.

Sessions last up to six hours. The server retains up to 256 sessions and can lose them on restart. On `410` with `code=cursor_expired`, restart without a cursor. Legacy servers use the returned `seed` and `next_offset` as `seed` and `offset`.

**Search.** `GET /api/search?q=sample&limit=20` returns a single object with `query`, `authors`, `albums`, `works` and `characters`. Paginated search uses `GET /api/search/{scope}` where the scope is `albums`, `authors`, `works` or `characters`. Send `q`, `limit` and optionally `cursor`. The response contains `query`, `scope`, `items`, `next_cursor` and `has_more`.

Album search applies catalog filters before pagination. Results follow FTS5 relevance with a stable ID tie-breaker. Scoped search has no year facets. HoneyBox uses the library years for that picker.

## Media delivery

Resolve paths from the response against the selected origin. Serve binary responses without applying JSON compression. Clients can use conditional requests with `If-None-Match` on cached assets.

| Route | Behavior |
| --- | --- |
| `GET /api/authors/{id}/avatar` | Artist artwork |
| `GET /api/media/{id}/thumb` | Cached thumbnail |
| `GET /api/media/{id}/display` | Smaller representation of a large still image. Use the original when unavailable. |
| `GET /api/media/{id}/file` | Original file. Support `HEAD`, `Range`, `Accept-Ranges: bytes`, `206`, `Content-Range` and `416`. |

- `is_animated` is true for multi-frame images, false for still images and videos, and null for unknown or damaged files. The server inspects GIF, APNG, WebP, HEIF and AVIF containers.
- `has_motion` is true when the album has a video or an animated image. With no video and unknown image status, it can be null. Preserve `has_video` and `has_animated_images` separately.
- `display_url`, `display_width`, `display_height` and `display_size_bytes` are optional. Derivatives use JPEG for opaque images or WebP for transparency, with a maximum long edge of 2048 pixels. The server preserves orientation and color profiles, avoids upscaling and skips derivatives larger than the original. Videos and animations use `file_url`.
- Change `content_version` when replacing a file under the same media ID. Preserve the `v` query parameter through proxies. A matching ETag can return `304`. A missing display derivative can return `404` while it is being generated.

## Administration

All paths in this table are relative to `/api/admin`. Keep this API on a trusted network. Every `PATCH`, `PUT`, `POST` and `DELETE` requires `X-HoneyBase-Admin: 1`. This fixed CSRF header is public. HoneyBase 1.1 does not authenticate users or issue sessions.

| Method and path | Behavior |
| --- | --- |
| `GET /stats` | Counts for artists, albums, untagged albums, files, works and characters |
| `GET /authors` | Artists with profile links and counts |
| `GET /authors/{id}/top-characters` | Tag suggestions ordered by artist usage. `limit` defaults to 24 and accepts 1–100. |
| `GET /albums` | Numbered pages with `items`, `total`, `page`, `page_size` and `pages` |
| `GET /albums/{id}` | Admin album details with ordered files |
| `GET /tags` | Works and characters with aliases and usage counts |
| `PATCH /albums/{id}` | Change `title`, `release_date` or `cover_media_id`. Returns the updated album. |
| `PUT /albums/{id}/characters` | Replace the complete character selection. Can create works and characters. |
| `DELETE /albums/{id}` | Permanently remove the album and its files |
| `DELETE /media/{id}` | Remove one file |
| `POST /media/batch-delete` | Remove files by an `ids` array. At least one ID must exist. |
| `PATCH /authors/{id}` | Change the name, bio or complete list of profile links |
| `DELETE /authors/{id}` | Remove the artist, albums, files, directory and links |
| `PATCH /works/{id}` and `PATCH /characters/{id}` | Change `name` or comma-separated `alt_names`. For a character, `work_id` moves it to another work. |
| `POST /works/merge` and `POST /characters/merge` | Move assignments from `source_id` to `target_id` and remove the source. Merging works also combines same-named characters. |
| `DELETE /works/{id}` and `DELETE /characters/{id}` | Remove tag assignments. Deleting a work also removes its characters. Albums and media remain. |

### Admin pages and edits

Admin album pages start at 1. `page_size` defaults to 60 and accepts up to 200. Use `author_id`, `work_id`, `character_id`, `untagged=true` and `q` (up to 200 characters) to filter. Sort by `newest`, `oldest`, `title`, `media_desc` or `media_asc`. Admin cards use `author_name` and `actual_media_count`. A deletion shifts later page boundaries. Reload the page containing the next unseen offset and deduplicate by album ID.

An album patch leaves omitted fields unchanged. Send `release_date: null` to clear the date. A cover must belong to the album. Setting it to null has no effect. Editing titles and names leaves existing filesystem paths in place.

A tag assignment replaces the entire set. The example keeps two existing character IDs and adds a character to an existing work. Send `work_name` instead of `work_id` to create or match a work by name.

```json
{
  "character_ids": [12, 19],
  "new": [{"character_name": "Example Character", "work_id": 7}]
}
```

Sending empty arrays clears all tags. When an artist patch includes `links`, send the full desired list and keep the IDs of links being edited. Omit `links` to preserve them. `sync_enabled` is read-only. Refresh before editing shared records because writes have no version precondition.

### Deletion and recovery

Deleting the last file removes its album. Check `album_deleted` and `deleted_album_ids` before refreshing the open album. Batch replies can include `missing_media_ids`. A successful response with `file_errors` means the database change committed but some file operations failed. Check the filesystem before trying again.

Admin writes may wait up to 60 seconds for the shared database lock. Use a request timeout of at least 90 seconds. Avoid replaying a write after a transport failure. Read the affected record first.

| HTTP status | Recovery |
| --- | --- |
| `403` | Check the admin header and proxy forwarding. |
| `404` | Refresh the parent list or fall back to the original for a missing display image. |
| `410` | Restart an expired feed cursor session. |
| `416` | Check the requested byte range against the original file length. |
| `422` | Check the body, query and cursor. `detail` can be a string or an array of validation messages. |
| `503` | The write lock timed out. Retry after the scan or import finishes. |

For indexing, metadata backfill and recovery procedures, see [server operations](SELF_HOSTING.md#operations-and-recovery).
