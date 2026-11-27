#!/usr/bin/env bash
# Score candidate proxies against the target that actually matters.
#
# "Quality 87" from a proxy list means nothing. The only question here is:
# does agentrouter's Aliyun WAF serve JSON (pass) or its captcha page (fail)
# from that exit, and does it keep doing so across attempts.
#
# Reads one candidate per line:  host:port  or  http://host:port / socks5://host:port
# Usage: ./proxy-qualify.sh candidates.txt [attempts]
#
# Exit code: 0 if at least one candidate passed every attempt, 1 otherwise.

set -uo pipefail

LIST="${1:?usage: proxy-qualify.sh candidates.txt [attempts]}"
ATTEMPTS="${2:-3}"
PROBE_URL="${PROBE_URL:-https://agentrouter.org/v1/models}"
MAX_TIME="${MAX_TIME:-20}"

[ -r "$LIST" ] || { echo "cannot read $LIST" >&2; exit 2; }

printf '%-28s %-6s %-7s %-8s %s\n' "candidate" "pass" "median" "egress" "org/asn"

any_pass=0

while IFS= read -r raw; do
    cand="${raw%%#*}"
    cand="$(echo "$cand" | tr -d '[:space:]')"
    [ -z "$cand" ] && continue

    case "$cand" in
        *://*) proxy="$cand" ;;
        *)     proxy="http://$cand" ;;
    esac

    ok=0
    times=()
    egress=""
    org=""

    for _ in $(seq 1 "$ATTEMPTS"); do
        body="$(mktemp)"
        read -r code secs < <(
            curl -sS -o "$body" -w '%{http_code} %{time_total}' \
                --max-time "$MAX_TIME" -x "$proxy" "$PROBE_URL" 2>/dev/null \
                || echo "000 0"
        )
        ct="$(head -c 1 "$body" 2>/dev/null)"
        # A WAF pass is 401 application/json. A WAF challenge is 200 text/html,
        # and a dead proxy is 000 / 4xx-5xx from the proxy itself.
        if [ "$code" = "401" ] && [ "$ct" = "{" ]; then
            ok=$((ok + 1))
            times+=("$secs")
        fi
        rm -f "$body"
    done

    if [ "$ok" -gt 0 ]; then
        info="$(curl -sS --max-time "$MAX_TIME" -x "$proxy" https://ipinfo.io/json 2>/dev/null)"
        egress="$(printf '%s' "$info" | jq -r '.ip // "?"' 2>/dev/null)"
        org="$(printf '%s' "$info" | jq -r '.org // "?"' 2>/dev/null)"
    fi

    median="-"
    if [ "${#times[@]}" -gt 0 ]; then
        median="$(printf '%s\n' "${times[@]}" | sort -n | awk '{a[NR]=$1} END {printf "%.2fs", (NR%2 ? a[(NR+1)/2] : (a[NR/2]+a[NR/2+1])/2)}')"
    fi

    printf '%-28s %-6s %-7s %-8s %s\n' "$cand" "$ok/$ATTEMPTS" "$median" "${egress:--}" "${org:--}"

    [ "$ok" -eq "$ATTEMPTS" ] && any_pass=1
done < "$LIST"

[ "$any_pass" -eq 1 ] && exit 0 || exit 1
