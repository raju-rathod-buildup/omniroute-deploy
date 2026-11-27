# agentrouter / deepseek-v4-flash — "Stream ended before producing a non-ping SSE event"

## Symptom
Requests to `agentrouter/deepseek-v4-flash` through OmniRoute fail with:
```
Stream ended before producing a non-ping SSE event (agentrouter/deepseek-v4-flash)
```

## Root cause: upstream Aliyun WAF blocks this server's IP
OmniRoute sends `stream: true` to the upstream. The upstream
(`https://agentrouter.org/v1/chat/completions`) does **not** return a normal
JSON/SSE API response from this server — it returns an **Alibaba Cloud WAF
CAPTCHA page** (`text/html`, "Access Verification", `aliyun_waf_*` markers).

Because the response body is HTML instead of SSE, OmniRoute's stream parser
finds no real event and reports the generic "stream ended" error. The OmniRoute
log line `[ProxyEgress] agentrouter status=error` is the real signal.

### Evidence (reproducible)
- Upstream host: `agentrouter.org` → `8.214.161.192` (Alibaba ALB), TLS valid.
- `GET /`, `GET /v1/models`, `POST /v1/chat/completions` (stream **and**
  non-stream), **with and without** an API key → all return the WAF HTML page.
- Egress IP of this VM / container: **`34.131.117.234`** (GCP).
- The block follows the **IP**, not the key (no-auth requests are blocked too).

So this is an IP-reputation / geo block by agentrouter's WAF aimed at this
GCP Singapore IP — **not** a misconfiguration in OmniRoute, and **not** an
invalid API key.

## What will NOT fix it
- Changing the model name, streaming on/off, or headers.
- Re-entering the key in OmniRoute (the block happens before auth).
- Restarting OmniRoute.

## Fixes (pick one)
1. **Route egress through a clean proxy / different IP.** In OmniRoute, set a
   custom proxy for the `agentrouter` connection (the row already has
   `proxy_enabled=1` but **no proxy node is assigned** — `provider_nodes` is
   empty). Add a provider node pointing at an HTTP/SOCKS proxy whose egress IP
   agentrouter's WAF accepts, then attach it to this connection. Watch for
   AgentRouter's ToS about proxying.
2. **Use a different provider/model** that isn't behind this WAF.
3. **Contact AgentRouter support** and ask them to whitelist `34.131.117.234`
   or issue an API key/route that bypasses the CAPTCHA for datacenter IPs.

## Note on OmniRoute behaviour
When the upstream dies before any content, OmniRoute retries once
(`closed the stream early … retrying once`) and then surfaces the generic
"stream ended" error. The underlying `[ProxyEgress] … status=error` is the
useful line to read in `docker logs omniroute`.