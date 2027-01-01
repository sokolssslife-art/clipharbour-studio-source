# NOTICE — modifications to Postiz (AGPL-3.0)

This work is a modified version of **Postiz v1.47.0** (https://github.com/gitroomhq/postiz-app, commit 231b11d38629efca902ef2b49b1653bc20e2ed59), Copyright © the Postiz authors, licensed under the GNU AGPL-3.0. Our modifications are licensed under the same AGPL-3.0 terms.

Modified by: Kostiantyn Sokolov, trading as Job Card (UK) — ClipHarbour Studio. Last change: 31.12.2026.

## Changed upstream files (postiz-overlay/overrides/)
| File in the image | Change (27.12.2026, TikTok App Review compliance) |
|---|---|
| `libraries/nestjs-libraries/src/integrations/social/tiktok.provider.ts` | Requests only the 3 TikTok scopes we use; returns the full creator_info to the composer; privacy level never falls back to PUBLIC (the user must pick); TikTok Content Sharing Guidelines checks; post-status polling; analytics / video-list calls disabled (Display API scopes not requested). |
| `libraries/nestjs-libraries/src/dtos/posts/providers-settings/tiktok.dto.ts` | Validation of the TikTok post settings (privacy level incl. SELF_ONLY, duet/stitch/comment toggles, brand-content / brand-organic disclosure). |
| `apps/frontend/src/components/new-launch/providers/tiktok/tiktok.provider.tsx` | TikTok post-settings panel driven by creator_info: creator nickname, privacy dropdown without a preset value, interaction options as allowed by TikTok, branded-content / your-brand disclosure and the consent text TikTok requires. |

## Added (not part of upstream)
- `postiz-overlay/Dockerfile.clipharbour` — overlay build on the pinned upstream image.
- `caddy/*` — reverse-proxy config: sign-in page title and branding script injection, hiding the upstream testimonial panel on the sign-in page, AGPL "Source code" link injection on every HTML page, MCP endpoints blocked by default (opt-in), `build_caddy.sh` recipe (Caddy v2.11.9 + github.com/caddyserver/replace-response, Apache-2.0).
- `brand/clipharbour-brand.js`, `brand/clipharbour-source.js` — client-side branding and the AGPL source link.
- `kit/*` — deployment, backup, restore and monitoring scripts.

No upstream copyright or licence notices were removed.
