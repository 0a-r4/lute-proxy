# Deployment & Troubleshooting

::: warning HTTPS Required in Production
Lute Proxy serves plain HTTP on `0.0.0.0:<port>`. External clients (especially live Roblox game servers) block unencrypted `http://` endpoints. Place a TLS-terminating proxy or PaaS edge in front of Lute Proxy in production.
:::

## Deploying to PaaS (Railway, Fly.io, Render)

1. Bundle the Linux binary (`lute-proxy`), `config.toml`, and `middleware.luau` in your deployment directory or container.
2. Set `port` in `config.toml` to match the port expected by the platform (for example `8080`). Lute Proxy reads the port from `config.toml`, not from a `PORT` environment variable.
3. Configure the platform healthcheck path to `/health` (expects HTTP `200` with `{"status":"ok"}`).
4. Use the HTTPS URL provided by the platform as your client endpoint.

## Deploying on a VPS with HTTPS

### Caddy

Run Lute Proxy on port `8080`, then point Caddy at it in `/etc/caddy/Caddyfile`:

```caddy
proxy.example.com {
	reverse_proxy localhost:8080
}
```

Caddy provisions and renews TLS certificates automatically.

### Cloudflare Tunnel

Run Lute Proxy locally on port `8080` and expose it over HTTPS without opening inbound firewall ports:

```bash
cloudflared tunnel --url http://localhost:8080
```

For a persistent custom domain, configure a named tunnel in the Cloudflare Zero Trust dashboard routing `proxy.example.com` to `http://localhost:8080`.

## Troubleshooting (FAQ)

### `401 Unauthorized`

- **Cause:** `X-Proxy-Auth` header is missing or does not match `auth_token` in `config.toml`.
- **Fix:** Verify the exact `auth_token` value in `config.toml`, check for trailing spaces, and restart Lute Proxy after editing.

### `403 Forbidden`

- **Cause:** The hostname in `X-Target-Url` is not listed in `allowed_hosts`.
- **Fix:** Add the exact host (for example `api.openai.com`) to `allowed_hosts` in `config.toml`. Subdomains require explicit entries.

### Requests Blocked Due to Missing HTTPS

- **Cause:** Live clients (such as Roblox game servers) reject `http://` URLs.
- **Fix:** Serve Lute Proxy behind Caddy, Cloudflare Tunnel, or a PaaS HTTPS endpoint, and pass the `https://` URL to the client.
