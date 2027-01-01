# ClipHarbour Studio — corresponding source (AGPL-3.0)

ClipHarbour Studio is a hosted and self-hosted social-video scheduling studio offered by Job Card (Kostiantyn Sokolov, trading as Job Card, UK). It is built on **Postiz**, which is licensed under the **GNU Affero General Public License v3.0** (AGPL-3.0). This repository publishes the complete source of our modifications, so every user of a ClipHarbour Studio server can obtain the corresponding source, as section 13 of the AGPL-3.0 requires.

## Upstream
| Item | Reference |
|---|---|
| Upstream project | Postiz — https://github.com/gitroomhq/postiz-app |
| Upstream version | **v1.47.0**, tag commit `231b11d38629efca902ef2b49b1653bc20e2ed59` |
| Upstream image (build base) | `ghcr.io/gitroomhq/postiz-app@sha256:60ea50479116d319b1feda4a74398492c251a5cae0cc1b9a1889ca64aa017397` (Postiz v1.47.0) |
| Upstream licence | AGPL-3.0 (full text in [LICENSE](LICENSE)) |

## What is here
| Path | What it is |
|---|---|
| `postiz-overlay/Dockerfile.clipharbour` | Builds our image `clipharbour-postiz:tiktok-compliant`: the pinned upstream image + the three files in `overrides/`, then rebuilds backend, orchestrator and frontend. |
| `postiz-overlay/overrides/` | Our modified versions of three upstream Postiz files (TikTok provider, TikTok settings DTO, TikTok post-settings UI). |
| `caddy/` | Reverse-proxy configuration: `Caddyfile` (HTTPS, sign-in branding, AGPL source link, MCP endpoints blocked by default), `Caddyfile.ip-http` (trial through an SSH tunnel), `caddy-mcp/` (blocked/enabled snippets), `build_caddy.sh` (rebuild of the custom Caddy v2.11.9 binary with the replace-response plugin). |
| `brand/` | Browser scripts served by Caddy: `clipharbour-brand.js` (renames visible "Postiz" branding on the sign-in pages), `clipharbour-source.js` (adds the "Source code (AGPL-3.0)" link to every page). Postiz bundles themselves are not altered by these. |
| `kit/` | Deployment and operations scripts of the Own-Server kit: `docker-compose.yml`, `env.example` (no secrets), backup/restore scripts, Care health check and off-server backup copy. |

## Build
```bash
cd postiz-overlay && docker build -f Dockerfile.clipharbour -t clipharbour-postiz:tiktok-compliant .
```
x86_64 (amd64) only. The full upstream source for the base image is the Postiz v1.47.0 tag above; this repository contains every file we changed or added.

## Not included (on purpose)
Secrets (`.env`, keys, tokens, passwords), production server addresses, the prebuilt Caddy binary (rebuild it with `caddy/build_caddy.sh`), and our legal web pages (not part of the program).

See [NOTICE.md](NOTICE.md) for the list of modifications. Contact: hello@getjobcard.co.uk
