# HoneyBox

HoneyBox is an iOS **viewer client** for a self-hosted [HoneyBase](docs/API.md) media library server. Content ingestion and metadata live on the server (CLI); the app streams thumbnails, images, and videos over HTTP and only mutates lightweight viewer state (favorites + album views).

## Requirements

- **Xcode** 26.3 or newer
- **iOS** 26.2+ deployment target (iPhone and iPad)
- **Swift** 5
- A reachable HoneyBase instance (LAN and/or Tailscale)

## HoneyBase API contract

Exact backend contract for agents and contributors:

| File | Purpose |
|------|---------|
| [`docs/API.md`](docs/API.md) | Human-readable HTTP API overview |
| [`docs/openapi.json`](docs/openapi.json) | OpenAPI 3.1 schema exported from HoneyBase |

JSON uses `snake_case`. Relative media URLs are resolved against the active server base URL.

## Build and run

1. Open `HoneyBox.xcodeproj` in Xcode.
2. Select the **HoneyBox** scheme and a simulator or device.
3. Build and run (**⌘R**).
4. On first launch, add your HoneyBase LAN and/or Tailscale URLs in the server setup screen (priority order). The app probes `GET /api/health` and prefers LAN when available.

## What it does

- **Главная (Home):** Library stats, recent albums, favorites, authors row, connection mode, Settings.
- **Фид (Feed):** Full-screen vertical album feed with horizontal media paging, view recording, and favorites.
- **Авторы (Authors):** Author list and profiles with avatars, bios, platform links, and album grids.
- **Поиск (Search):** Unified search plus browse works/characters and their tagged albums.
- **Viewer:** Pinch/double-tap zoom, video playback via HTTP Range, share/save, media favorite toggle.
- **Settings:** Active server / LAN vs Tailscale mode, editable URL list + override, cache limit & clear, optional Face ID lock.

## Project layout

| Area | Role |
|------|------|
| `HoneyBox/App/` | App entry, environment, lock, small utilities |
| `HoneyBox/Domain/` | API models and URL helpers |
| `HoneyBox/Data/Networking/` | HoneyBase client + LAN/Tailscale connection manager |
| `HoneyBox/Data/Cache/` | Bounded memory + disk LRU media cache |
| `HoneyBox/Presentation/` | SwiftUI tabs, feed, authors, search, viewer, settings |
| `HoneyBoxTests/` | DTO decoding, URL resolution, resolver fallback, LRU eviction |
| `docs/` | HoneyBase OpenAPI + API markdown |

## Privacy note

This repository is public. Do not commit real creator names, archive details, or personal server hostnames / Tailscale domains / IPs. Configure your own URLs locally in Settings.
