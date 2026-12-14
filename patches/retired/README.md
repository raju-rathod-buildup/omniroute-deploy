# Retired source patches

## 0011-combo-gate-accept-sse-comments.patch — superseded by upstream v3.8.50

Fixed upstream. `open-sse/services/combo/validateQuality.ts` now reads:

    if (trimmed.startsWith("data:") || trimmed.startsWith("event:") || trimmed.startsWith(":"))

with a comment describing the same keep-alive case our patch was written for
(`nara` sends ": ka", `freetheai` sends ": freetheai keepalive").

Upstream trims once and tests for a leading ":". Our patch was slightly stricter —
it skipped *repeated* blank/comment lines and then required a real SSE field
(`data|event|id|retry`), bounded to 50 lines. Upstream's version covers every case
observed on this deploy. Re-apply ours only if a provider is seen sending several
comment lines before its first frame, which would still satisfy upstream's check
anyway (the first trimmed char is still ":").

Verified redundant against v3.8.50 on 2026-08-27: `git apply --check` fails because
the target line already carries the fix, not because of drift.

## Retired when moving the base from v3.8.51 to v3.8.55 (2026-12-14)

Each was re-checked against v3.8.55 by rebasing the whole patch stack; these five conflicted
because upstream shipped the same fix:

- **0001-client-base-path-inline** — `getDeployBasePath()` now reads `process.env.NEXT_PUBLIC_OMNIROUTE_BASE_PATH`
  by direct member access so Next inlines it (#18062). Same bug, same fix.
- **0009-local-node-model-listing** — embedding/rerank pickers now list local nodes' models via
  `listProviderNodeModalityListings()` (synced + custom rows). Upstream no longer probes `/models`
  live, so a node whose models were never synced/added may show an empty picker where ours did not.
- **0012-client-graph-provider-alias-leaf** — upstream has the same `open-sse/services/providerAlias.ts`
  leaf module and `controlCenter.ts` imports from it.
- **0013-codebuddy-ua-leaf-untaint-registry** — upstream moved `CODEBUDDY_CN_USER_AGENT` to
  `providerHeaderProfiles.ts`, which the registry imports.
- **0015-provider-models-stale-content-length** — upstream resolves the compatible node prefix and
  strips stale encoding headers (`stripStaleEncodingHeaders`, #14092).

Also dropped from still-active patches: 0016/0017/0018's TTS pieces and 0020's `useLiveDashboard`
reconnect rewrite (upstream's own reconnect cap + reset-on-welcome replaces it; the
`MaintenanceBanner` threshold part of 0020 is kept). Several other patches were re-ported by hand
because upstream moved the code (e.g. `imageRegistry.ts` data now lives in `imageRegistryData.ts`).
