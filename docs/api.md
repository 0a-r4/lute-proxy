# HTTP API & Errors

## Required Request Headers

| Header | Required | Description |
| :--- | :--- | :--- |
| `X-Proxy-Auth` | Yes | Must match `auth_token` in `config.toml`. |
| `X-Target-Url` | Yes | Full target URL (`http://` or `https://`). Whitespace, control characters, and `@` userinfo are rejected. |

## Request Example

```bash
curl -i http://localhost:8080 \
  -H "X-Proxy-Auth: change-me-to-a-strong-secret-token" \
  -H "X-Target-Url: https://httpbin.org/get"
```

## Header Stripping & Encoding

To prevent token leaks and hop-by-hop conflicts, Lute Proxy strips these headers (case-insensitive) automatically:

- **Stripped from incoming requests:** `x-proxy-auth`, `x-target-url`, `host`, `connection`, `keep-alive`, `proxy-authenticate`, `proxy-authorization`, `proxy-connection`, `te`, `trailer`, `transfer-encoding`, `upgrade`, `content-length`, `accept-encoding`.
- **Stripped from responses:** `connection`, `keep-alive`, `transfer-encoding`, `content-length`, `content-encoding`.
- **Encoding override:** Lute Proxy sets `Accept-Encoding: identity` on all outbound requests so upstream responses arrive uncompressed for middleware inspection.

## Built-in Endpoint & Error Codes

`GET /health` bypasses authentication and returns `200 OK` with `{"status":"ok"}`.

All proxy errors return JSON in the format `{"error":"<Code>","message":"<Reason>"}`:

| Status | Error Code | Condition |
| :--- | :--- | :--- |
| `400` | `BadRequest` | Missing `X-Target-Url`, unsupported scheme (only `http`/`https` allowed), whitespace/control chars, `@` userinfo, or invalid port. |
| `401` | `Unauthorized` | Missing `X-Proxy-Auth` header or token mismatch against `auth_token`. |
| `403` | `Forbidden` | Target host is not listed in `allowed_hosts`. |
| `500` | `InternalServerError` | Unhandled runtime error in `middleware.luau` (`onRequest` or `onResponse`) or internal handler failure. |
| `502` | `BadGateway` | Upstream HTTP request failed (DNS error, connection refused, or network error). |
