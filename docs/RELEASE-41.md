# Speedify JSON and installation recovery — 0.1.35+inseego.41-1

A fresh router had no `speedify-uplinks.json` cache. The old pipeline could report success with an empty output, then pass that empty string to `jq --argjson`. This failed status generation, leaving the page without a usable reply and its Install button disabled. The failure was reproduced with a fresh-device fixture before this fix.

Optional caches and configuration now always resolve to one typed JSON value, including missing, empty, truncated or wrong-shape files. Status output normalizes adapter/account fields, and empty vendor CLI replies cannot create an invalid cache.

Install jobs carry timestamps. A historical running job with no live installer becomes a retryable error after the queue grace period; an actual running installer keeps the button disabled even if its job file is missing. Queued jobs retain a short startup grace period. Viewing status does not download Speedify or alter routing.

The page displays a clear availability message and **Retry status** for empty, HTML or incomplete responses. Install becomes enabled after a valid fresh-device reply, and no install is submitted without confirmation. Genuine installer activity remains protected against duplicate clicks. The official GUI stays at the top; Speedify remains optional. OTA default OFF and QManager-only password recovery remain included.

Validation: 25 Speedify backend tests cover the reproduced failure, empty/corrupt caches, invalid field types, interrupted/queued/active installs and existing routing, ownership and account safeguards. Browser checks use a status fixture emitted by the actual fresh-device shell backend, then cover status recovery, enabled Install, cancelled installation, non-JSON responses and mobile width. See [verification](../verification/release-41.json).
