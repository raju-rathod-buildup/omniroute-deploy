#!/bin/sh
# Proxy pool auto-rotator.
#
# Why this exists: OmniRoute caches proxy resolution per connection until the
# registry generation changes (src/lib/db/settings.ts proxyResolutionCache), so
# a pool with round-robin stays pinned to whichever member resolved first.
# PATCHing the pool with its own current strategy is a settings no-op but bumps
# that generation, forcing the next request to re-resolve and the round-robin
# cursor to advance. The strategy is read first so a dashboard choice of
# sticky/random/latency is never overwritten.
set -u

INTERVAL="${ROTATE_INTERVAL_SECONDS:-1800}"
SCOPES="${ROTATE_SCOPES:-global}"
URL="${OMNIROUTE_URL:-http://omniroute:20128}"
KEY="${ROTATE_API_KEY:?ROTATE_API_KEY is required}"

echo "proxy-rotator up: interval ${INTERVAL}s scopes ${SCOPES}"

while :; do
    failures=0
    for s in $SCOPES; do
        scope=${s%%:*}
        sid=""
        [ "$s" != "$scope" ] && sid=${s#*:}

        q="scope=$scope"
        [ -n "$sid" ] && q="$q&scopeId=$sid"

        strategy=$(curl -sS --max-time 15 "$URL/api/settings/proxies/pool?$q" \
            -H "Authorization: Bearer $KEY" \
            | sed -n 's/.*"strategy":"\([a-z-]*\)".*/\1/p')
        # Never guess: if the read failed, skip this scope rather than PATCHing
        # a default that would overwrite a dashboard choice (sticky/latency).
        if [ -z "$strategy" ]; then
            echo "$(date -u +%FT%TZ) rotate scope=$scope${sid:+ scopeId=$sid} SKIP (pool read failed)"
            failures=1
            continue
        fi

        body="{\"scope\":\"$scope\""
        [ -n "$sid" ] && body="$body,\"scopeId\":\"$sid\""
        body="$body,\"strategy\":\"$strategy\"}"

        code=$(curl -sS --max-time 15 -o /tmp/rotate.out -w '%{http_code}' -X PATCH \
            "$URL/api/settings/proxies/pool" \
            -H "Authorization: Bearer $KEY" \
            -H 'Content-Type: application/json' \
            -d "$body")

        echo "$(date -u +%FT%TZ) rotate scope=$scope${sid:+ scopeId=$sid} strategy=$strategy http=$code"
        [ "$code" = "200" ] || failures=1
    done
    # A failed pass (app still booting, auth hiccup) is retried in a minute
    # rather than eating the whole interval.
    if [ "$failures" = "1" ]; then
        sleep 60
    else
        sleep "$INTERVAL"
    fi
done
