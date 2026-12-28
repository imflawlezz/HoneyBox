# HoneyBox

HoneyBox is a native iPhone and iPad client for browsing a personal media library. Explore albums by artist, work or character, swipe through the feed and manage your collection in place.

**This repository ships the iOS client only.** No server or server installer is provided. You can implement the [HoneyBase HTTP API](docs/API.md) in any language, using any storage backend. The [OpenAPI schema](docs/openapi.json) defines the endpoints and response formats.

<p align="center">
  <img src="docs/screenshots/home.webp" width="32%" alt="Home with artist shortcuts, new albums and viewing history">
  <img src="docs/screenshots/search.webp" width="32%" alt="Search with featured artwork and filters for artists, works and characters">
  <img src="docs/screenshots/artists.webp" width="32%" alt="Artists with previews of their illustrations">
</p>

<details>
<summary>Characters, albums and playback</summary>

<p align="center">
  <img src="docs/screenshots/character.webp" width="32%" alt="Wikipe-tan illustrations by three artists">
  <img src="docs/screenshots/feed.webp" width="32%" alt="Feed showing Hanafuda by らいみぃ">
  <img src="docs/screenshots/album.webp" width="32%" alt="Wikipedia 25 album by danierun">
</p>

[Open the full-screen viewer screenshot](docs/screenshots/viewer.webp)

</details>

The demo library features color illustrations by six artists. [Artwork credits and licenses](docs/screenshots/README.md)

## Get started

1. **Build the app.** Open `HoneyBox.xcodeproj` in Xcode 26.3 or later. Select the `HoneyBox` scheme and an iOS 26.2 or later simulator or device. For a physical device, choose a signing team and a bundle identifier available to that team. See [local signing](#local-signing).
2. **Connect.** Run the app and enter one server root per line. Include the scheme and any nonstandard port. Allow Local Network access when connecting over Wi-Fi. Save the list.

For example, a library with a local route and a private HTTPS route could use these addresses. Replace them with your own.

```text
http://honeybase.local:8420
https://library.example.com
```

HoneyBox tries addresses in order. Put the preferred route first and use **Menu → Servers** to reorder them. All addresses should serve the same library. Leave off `/api`, `/admin` and `/api/health`.

## Browse and play

| Screen | Controls |
| --- | --- |
| Home | Browse recent albums, favorites, viewing history and a random selection. Use **More** to open a full collection. |
| Feed | Swipe vertically between albums and horizontally between files. Hold the media to pause. Tap to open the viewer. Video starts muted by default. |
| Viewer | Pinch to zoom, double-tap to switch between fit and fill, tap the center for controls or an edge to turn the page. Tap the counter to jump to a file. Swipe down to close. |
| Artists and Search | Find artists, works, characters and albums. Filter albums by release year, favorites, motion and views. Start a feed from a filtered collection. |

The heart marks the **album** as a favorite. Views and favorites are stored on the server. **Menu** also contains playback preferences, tap direction, looping, layout, cache limits and connection details.

## Manage a library

**Admin Mode is off by default.** Enable it in **Menu** to reveal editing controls. Use it only on a trusted network. The switch controls which buttons appear in the app. Enforce access to write operations on your server.

- In **Feed**, long-press the **album button** (stacked rectangles) to edit details, change tags or choose **Delete Album**. Holding the photo itself pauses playback.
- In an **album**, open the menu to change the title or date, assign characters, select several files or delete the album. Long-press a thumbnail or use the viewer menu to set a cover or remove a file.
- On **artist, work and character pages**, use the pencil to edit profiles or manage tags. An artist’s page also links to their untagged albums.
- Open **Menu → Admin** for library counts, filtered album search and the untagged queue. **Tag & Next** saves the current selection and advances through the queue.

> **Deletion is permanent.** Removing the last file also removes its album. **Instant Delete** skips confirmation for albums and files, including batch selections and albums deleted from Feed. It is off by default. **Quick Delete** adds temporary trash buttons to a single album. Artist deletion still requires typing the name.

## Local signing

Simulator builds work without a development team. For personal device builds, you can keep your team in `Config/Local.xcconfig`, which Git ignores. The project includes this file when present.

```xcconfig
DEVELOPMENT_TEAM = YOUR_TEAM_ID
```

For a simulator build from the repository root, run

```sh
xcodebuild -project HoneyBox.xcodeproj -scheme HoneyBox \
  -configuration Debug -destination 'generic/platform=iOS Simulator' \
  CODE_SIGNING_ALLOWED=NO build
```

## Reference

- [HoneyBase HTTP API, media delivery and admin operations](docs/API.md)
- [OpenAPI 3.1 schema](docs/openapi.json)

Keep personal server addresses, signing material, databases and media outside version control.
