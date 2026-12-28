# Run a library for HoneyBox

A working setup has three parts. HoneyBase indexes the media and stores metadata in SQLite. Its HTTP service serves JSON and media files. HoneyBox connects to that service over a trusted network.

**What you need first** — a separate HoneyBase 1.1 installation or a service implementing the [HTTP contract](API.md). This repository ships the iOS app and the [OpenAPI document](openapi.json). The server package, Python dependencies, storage paths, import layout and service entry point come from the server distribution.

If a server is already running, start with [Verify the server](#verify-the-server). If you are building a compatible backend, see [Implement the service](#implement-the-service).

## Prepare the host

1. Install the HoneyBase server using its distribution instructions. Activate the Python environment that contains `honeybase.cli`. Use the same configuration, working directory and service account for the CLI and the HTTP process.
2. Configure persistent storage for the SQLite database and media originals. Keep generated thumbnails and display images writable. Give the service access only to the library it manages. Keep backups outside the indexed media tree.
3. Restrict access to trusted devices before starting the service. HoneyBase 1.1 has no built-in sign-in. Its admin routes can delete files. A port forward to the public internet would expose those operations. Use a private LAN or VPN with access rules. Prefer HTTPS, especially when traffic leaves the host.
4. Use the server importer or its documented folder layout to add a small sample album. Include a still image, an animated image and a short video if possible. Verify this sample before indexing a large archive.

Run these commands **on the server**, in the configured HoneyBase environment. Check the installed CLI before starting the scan.

```sh
python -m honeybase.cli --help
python -m honeybase.cli scan --help
python -m honeybase.cli scan --workers 4
```

Start the HoneyBase HTTP service using its configured entry point. The examples below use port `8420`. If a reverse proxy terminates HTTPS, route the API and media paths to the same instance and preserve query strings, `Range`, `If-None-Match` and `X-HoneyBase-Admin`. Allow at least 90 seconds for admin writes. An admin write can wait up to 60 seconds for an ongoing scan or import to release the database lock.

## Verify the server

Run the following read-only checks from a machine that can reach the same address as the phone. Replace the example hostname and port. Use the server root without a trailing slash.

```sh
BASE='http://honeybase.local:8420'
curl -fsS "$BASE/api/health" | python3 -m json.tool
curl -fsS "$BASE/api/home" | python3 -m json.tool
curl -fsS "$BASE/api/albums?limit=1&include=media_items" | python3 -m json.tool
```

- **Health** should report `status`, `version` and `counts`. For 1.1, check `library_id` and `capabilities` too. Check every configured address. Each route to the same database should return the same library UUID, including after a restart.
- **Home** should contain the artist and album you imported. If health succeeds but the counts are zero, check that the scan and the running service open the same database and media directory.
- **Albums** should return a nonempty `items` array once at least one populated album has been indexed. Check the first album's `media_items`. The catalog route requires the `albums_catalog` capability.

For a 1.1 server with a sample album, use its first media item to check original delivery. If the server ignores the range header, it may send the entire file.

```sh
FILE_PATH=$(curl -fsS "$BASE/api/albums?limit=1&include=media_items" |
  python3 -c 'import json,sys; print(json.load(sys.stdin)["items"][0]["media_items"][0]["file_url"])')
curl -fsSI "$BASE$FILE_PATH"
curl -fsS -D - -o /dev/null --range 0-1023 "$BASE$FILE_PATH"
```

Expect `206 Partial Content` and a `Content-Range` header on the second request. Repeat with the `file_url` of a video if seeking fails. Open the corresponding `thumb_url` on the phone by appending it to the server root. For a large static photo, a missing `display_url` is normal while the derivative is being generated. The client can use the original.

## Connect the app

1. Build HoneyBox using the [Xcode instructions](../README.md#get-started). On the phone, open the health endpoint in Safari first. `localhost` on the phone means the phone itself.
2. Enter server roots one per line in the first-run form or **Menu → Servers → Edit Addresses**. An example configuration with a preferred LAN route and a VPN fallback is shown below.

   ```text
   http://honeybase.local:8420
   https://library.example.com
   ```

3. Save and grant Local Network access. Open **Menu → About** to check the selected server and API version. Open the sample album, try playback and seek in a video.
4. If you configured a VPN, test it away from the LAN. Confirm that the same library appears. Use **Menu → Servers** to reorder the routes.

To check administration without changing anything, request `GET /api/admin/stats` from the trusted network. Enable **Menu → Admin Mode** only on devices where you want the editing controls. The switch is a local preference. Enforce access on the network or proxy even when the controls are hidden.

## Operations and recovery

- **Back up the library** before upgrades and bulk changes. Use the server's backup procedure or stop writers and take a consistent snapshot of the database, originals and configuration. Verify that the backup restores into a separate directory.
- **Upgrade existing libraries.** HoneyBase 1.1 migrates its schema on startup. Run the metadata backfill below after migration. It is resumable. The second command optionally generates smaller display copies for the feed.
- **Plan scans around edits.** Scans, imports and admin writes share a lock. A `503` means the lock timed out. Retry later. After a network timeout, reload the affected record before resubmitting a write.
- **Handle deletions carefully.** The server removes originals. Deleting the last file removes the album. An artist deletion also removes that artist's albums and folder. The client cache cannot restore a library. If a successful response contains `file_errors`, inspect the server filesystem before repeating any action.

```sh
python -m honeybase.cli backfill-media --batch-size 500 --workers 4
python -m honeybase.cli backfill-media --generate-display --batch-size 200 --workers 4
```

## Troubleshooting

| Symptom | Check |
| --- | --- |
| Health works on the host only | Verify the service bind address, DNS, firewall and phone's Local Network permission. A loopback listener needs a reachable proxy. |
| Health returns HTML | Check the proxy path and sign-in redirects. HoneyBox expects JSON and does not perform browser-based sign-in. |
| Media fails on the fallback address | Resolve the returned relative URL against both roots. Verify proxy routing and match the two `library_id` values. |
| Video plays but seeking stalls | Check for `206` on the original file and preserve range headers through the proxy. |
| Admin reads work but writes return `403` | Forward `X-HoneyBase-Admin: 1` unchanged. This constant protects against cross-site requests and does not identify a user. |
| An album remains after a timed-out delete | Reload the album and inspect the server logs before retrying. Check for a concurrent scan or import. |

## Implement the service

An alternative backend can use any storage engine. Start with a read-only sample and expand in this order.

1. Give each artist, album, work, character and media file a stable integer ID. Link albums to artists, media to albums, characters to works, and albums to characters through a many-to-many relation. Keep the file order and cover media ID with the album. Store views and favorites separately from file discovery so rescans preserve them.
2. Serve health, home, album details, artists, search and the feed using the exact response shapes in the [schema](openapi.json). Return relative paths and preserve the top-level arrays used by the legacy routes.
3. Serve thumbnails, avatars and originals, including byte ranges on originals. Change `content_version` when replacing a file in place. Keep `library_id` stable for the logical library.
4. Advertise only supported capabilities. Test a second page of results, filtered search, animation flags and the same album through two addresses. The [API guide](API.md) describes cursor and fallback behavior.
5. Add [administration](API.md#administration) only after restricting access and testing restore procedures. Validate that cover IDs belong to the requested album and that filesystem operations stay inside the managed library.
