## 2026-12-27 - OpenClash selector cleanup

- Route Claude through AI under the existing Claude-specific safeguards, and route Speedtest through Proxy.
- Add the YouTube icon and place Airport in Zashboard Strategy. Keep GitHub’s dedicated manual policy available in the built-in profiles.

## 2026-12-27 - OpenClash service routing

- Route YouTube web, thumbnails, player APIs and video delivery through one manual selector. Collapse platform routes under Games, with DIRECT as the default.
- Route PayPal and the existing video provider rules through Proxy. Retain the Spotify selector in the APP profiles.

## 2026-12-25 - Plugin maintenance

- Exclude ZeroTier from x86 and N1, and verify its absence after defconfig and in firmware manifests. Remove its configuration and first-boot interface setup.
- Align Net-SNMP and udpxy builds with the validated 5.9.4-r3 and 1.0-25.2 versions. Continue refreshing the existing release-driven plugins at build time.

## 2026-11-05 - US-AI includes all San Jose nodes

- Remove only the numeric 5/6/7 condition in all three templates and the final overwrite. Include every name containing 美国圣何塞; preserve manual/stored selections, other routing and private data. Update regressions/docs; validate before push; no firmware build.

## 2026-11-01 - Dedicated GitHub routing

- Add the manual GitHub selector, public rule provider and priority GitHub/MCP fallbacks to all three profiles. Preserve ghcr.io on Docker, the QUIC/AI/Google prefix and all other settings. Add idempotent final-overwrite and collision/preservation regression gates. No build or live-router deployment.

## 2026-11-01 - Google service routing

- Move Antigravity and Gemini from AI to Google, including legacy overwrite repair and regression gates; preserve other AI routing, QUIC and saved selections. No firmware build.

## 2026-10-28 - public Proxy defaults

- Prefer the existing US country in all three manual Proxy selectors and offer US-AI once, with idempotent runtime repair and legacy/negative regressions. Preserve all other choices, AI/Google defaults, country Auto/Manual behavior, saved selections and sanitized public defaults. No firmware build or live deployment is implied.

## 2026-10-25 - public CI Ruby/Psych compatibility

- User-approved GitHub host toolchain upgrade: select Ruby 3.4.12 through a commit-pinned official setup-ruby action, verify the actual interpreter and retain older-runtime-safe parsing.

- Use safe_load_file for AI/US-AI/Docker fixtures and firmware helpers, add an API/security smoke gate and Docker semantic coverage, and validate both manual targets before swap/disk allocation. No private GitLab or live-router changes.

## 2026-10-25 - Tailscale upstream refresh

- Adopt upstream #80/#81 architecture and truthful firewall job status; update exact-anchor compatibility guards and fresh-source CI regressions. Refresh source for both firmware editions; preserve private/public configuration separation.

# Changelog

## 2026-10-25

- Third follow-up: restore approved LAN6 DHCPv6-client and dnsmasq3553/cache-off/MosDNS5335 forwarding defaults; retain empty identity/account templates. Update allowlist and fixtures without running extra checks, as requested; manually build the public x86 template.

- Second follow-up: also delete logical WAN/WAN6 idempotently and disable LAN IPv4 DHCP as explicitly approved; keep IPv6 and DNS customization pending. Extend isolated boot/negative regression checks.

- Follow-up: retain only user-approved public LAN 192.168.11.4 and gateway 192.168.11.1. Add exact allowlist and isolated first-boot tests; do not restore production DHCP/WAN/IPv6 settings.

- Publish the current reusable OpenWrt customizations as sanitized templates, without private configuration or history.
- Preserve proxy/DNS/UI/package improvements and regressions; change only private-specific validation to public-safe invariants.
- Pin the public MosDNS source with upstream attribution; preserve MIT and component-specific licenses.
- Disable unconfigured services and scheduled workflows, replace the personal wallpaper and add public publication checks.
