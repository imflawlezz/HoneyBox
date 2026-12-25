# HoneyBase HTTP API Contract (v1.0.0)

Configure HoneyBox with your own HoneyBase base URL(s). Typical examples:

- **LAN / mDNS:** `http://honeybase.local:8420`
- **LAN IP:** `http://192.168.1.10:8420` (use your server’s LAN address)
- **Tailscale Serve (HTTPS):** `https://honeybase.your-tailnet.ts.net` (no port when Serve terminates TLS)
- **Tailscale MagicDNS HTTP:** `http://honeybase.your-tailnet.ts.net:8420`
- **Tailscale IP:** `http://100.x.y.z:8420` (use your Tailscale IP)

All JSON responses use **`snake_case`** keys (in Swift, decode with `JSONDecoder.keyDecodingStrategy = .convertFromSnakeCase`).
Relative media URLs (`avatar_url`, `cover_thumb_url`, `thumb_url`, `file_url`) are resolved against the configured server base URL.
All timestamps are UTC ISO-8601 strings (`YYYY-MM-DDTHH:MM:SS+00:00`). Release dates are `YYYY-MM-DD` strings or `null`.

The machine-readable OpenAPI 3.1 schema lives at [`docs/openapi.json`](./openapi.json).

---

## Endpoints

### `GET /api/health`
Health check and library counts.
```json
{
  "status": "ok",
  "version": "1.0.0",
  "counts": {
    "authors": 1,
    "albums": 195,
    "media": 2351,
    "works": 0,
    "characters": 0
  }
}
```

### `GET /api/home`
Query params:
- `recent_limit` (default 20, 1–100)
- `favorites_limit` (default 20, 1–100)
- `recently_viewed_limit` (default 20, 1–100) — albums with `last_viewed_at`, ordered by `last_viewed_at DESC, id DESC`
- `random_limit` (default 20, 1–100) — random sample (`ORDER BY RANDOM()`)
```json
{
  "stats": {
    "authors": 1,
    "albums": 195,
    "media": 2351,
    "works": 0,
    "characters": 0,
    "favorite_albums": 0,
    "favorite_media": 0
  },
  "recent_albums": [ /* AlbumCard[] */ ],
  "favorite_albums": [ /* AlbumCard[] */ ],
  "recently_viewed_albums": [ /* AlbumCard[] */ ],
  "random_albums": [ /* AlbumCard[] */ ],
  "authors": [ /* AuthorSummary[] */ ]
}
```

### `GET /api/albums/random`
Random album sample for in-place Home shuffle (does not reload the full home payload).
Query params: `limit` (default 20, 1–100).
Returns `AlbumCard[]`.

### `GET /api/authors`
Returns `AuthorSummary[]`:
```json
[
  {
    "id": 1,
    "slug": "artist-one",
    "name": "Artist One",
    "bio": "",
    "avatar_url": "/api/authors/1/avatar",
    "album_count": 195,
    "media_count": 2351,
    "latest_release_date": "2026-12-21",
    "sources": [
      {
        "id": 1,
        "platform": "fanbox",
        "handle": "artist-one",
        "url": "https://example.com/artist-one",
        "avatar_url": "https://example.com/avatar.jpg",
        "is_avatar_source": true,
        "sync_enabled": true,
        "last_synced_at": null
      }
    ]
  }
]
```

### `GET /api/authors/{author_id}`
Returns `AuthorSummary` plus `"albums": AlbumCard[]` sorted by `release_date DESC, id DESC`. Returns `404` if not found.

### `GET /api/albums/{album_id}`
Returns full `AlbumDetail` (`AlbumCard` + ordered `media_items`):
```json
{
  "id": 1,
  "author_id": 1,
  "folder_name": "2026-12-21",
  "title": "Sample Album",
  "release_date": "2026-12-21",
  "cover_media_id": 1,
  "cover_thumb_url": "/api/media/1/thumb",
  "media_count": 12,
  "has_video": false,
  "source_platform": "local",
  "source_post_id": null,
  "source_url": null,
  "is_favorite": false,
  "view_count": 0,
  "last_viewed_at": null,
  "author": {
    "id": 1,
    "slug": "artist-one",
    "name": "Artist One",
    "avatar_url": "/api/authors/1/avatar"
  },
  "characters": [
    {
      "id": 1,
      "slug": "character-a",
      "name": "Character A",
      "alt_names": "",
      "work": {
        "id": 1,
        "slug": "series-one",
        "name": "Series One",
        "alt_names": ""
      }
    }
  ],
  "media_items": [
    {
      "id": 1,
      "filename": "sample_001.png",
      "kind": "image",
      "mime_type": "image/png",
      "width": 2048,
      "height": 2896,
      "duration_sec": null,
      "size_bytes": 4915200,
      "sort_order": 1,
      "is_favorite": false,
      "thumb_url": "/api/media/1/thumb",
      "file_url": "/api/media/1/file"
    }
  ]
}
```

### `GET /api/feed`
Reels-style mixed album feed. Each item includes `media_items` for horizontal page swiping.
Query params:
- `limit` (default 20, 1–50)
- `offset` (default 0)
- `seed` (optional int; omit on initial load/pull-to-refresh to get a fresh seed, pass returned `seed` for subsequent pages)

Mix strategy: interleaves ~40% recent, ~40% unseen (`view_count == 0`), ~20% favorites / previously viewed, deduplicated with graceful fallback.
```json
{
  "seed": 123456789,
  "items": [ /* AlbumDetail[] */ ],
  "next_offset": 20,
  "has_more": true
}
```

### `POST /api/albums/{album_id}/view`
Increments `view_count` and updates `last_viewed_at`.
```json
{
  "album_id": 1,
  "view_count": 1,
  "last_viewed_at": "2026-12-24T16:30:00+00:00"
}
```

### `POST /api/albums/{album_id}/favorite`
Optional JSON body `{"is_favorite": true}` (toggles if omitted).
```json
{ "album_id": 1, "is_favorite": true }
```

### `POST /api/media/{media_id}/favorite`
Optional JSON body `{"is_favorite": true}` (toggles if omitted).
```json
{ "media_id": 1, "is_favorite": true }
```

### `GET /api/search`
Unified SQLite FTS5 prefix search across authors, albums, characters, and works.
Query params: `q` (string), `limit` (default 20, 1–100).
```json
{
  "query": "Artist One",
  "authors": [ /* AuthorSummary[] */ ],
  "albums": [ /* AlbumCard[] */ ],
  "characters": [ /* CharacterSummary[] */ ],
  "works": [ /* WorkSummary[] */ ]
}
```

### `GET /api/works` & `GET /api/works/{work_id}`
Lists works with `character_count` and `album_count`; detail returns work + `characters[]` + tagged `albums[]`.

### `GET /api/characters` & `GET /api/characters/{character_id}`
Lists characters (optional `?work_id=<id>`) with nested `work` and `album_count`; detail returns character + `work` + tagged `albums[]`.

### `GET /api/media/{media_id}/thumb`
Returns cached JPEG thumbnail (max 600px) with `Cache-Control: public, max-age=86400` and `ETag` (`304 Not Modified` supported).

### `GET /api/media/{media_id}/file` (also supports `HEAD`)
Streams original image or video in 256 KB chunks with full RFC 7233 HTTP Range support (`Accept-Ranges: bytes`, `206 Partial Content`, `Content-Range`, `416 Range Not Satisfiable`) for `AVPlayer` seeking.

### `GET /api/authors/{author_id}/avatar`
Returns cached author avatar image with `Cache-Control: public, max-age=86400` and `ETag`, or `404` if no avatar is cached.

---

## Error Codes
- `404 Not Found`: missing author, album, media, work, character, avatar, or thumbnail.
- `416 Range Not Satisfiable`: invalid byte range on `/api/media/{media_id}/file`.
- `422 Unprocessable Entity`: invalid query or body parameters.
