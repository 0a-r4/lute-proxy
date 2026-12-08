# Lute Proxy

A lightweight, single-binary, programmable Luau HTTP proxy gateway for Roblox—powered by the official [Lute](https://lute.luau.org/) runtime (`uWebSockets` + `libuv`).

Lute Proxy lets Roblox developers handle external API forwarding, secret key injection, and request/response transformation in pure Luau without managing Node.js, Go, or Python servers.

---

## Features

- **Single-Binary Deployment:** Compiles via `lute compile` into a standalone executable (`lute-proxy` / `lute-proxy.exe`) with zero runtime dependencies.
- **Token Auth & Host Whitelist:** Enforces `X-Proxy-Auth` verification, strict `X-Target-Url` validation, exact `allowed_hosts` matching, and automatic stripping of internal and hop-by-hop headers.
- **Server-Side Secret Injection:** Automatically injects API keys (e.g., OpenAI, Discord) per target host from `config.toml`, overwriting any client-supplied header of the same name.
- **Pure Luau Middleware (`middleware.luau`):** Familiar `ModuleScript`-style `onRequest` (with short-circuit early responses) and `onResponse` hooks, isolated with `pcall` and falling back to pass-through mode when omitted.
- **Cloud-Ready:** Includes an unauthenticated `GET /health` endpoint for container and PaaS healthchecks.

---

## Quick Start

### 1. Obtain or Build the Binary

Build from source using [Rokit](https://github.com/rojo-rbx/rokit) and Lute:

```bash
rokit install
lute compile src/main.luau --output dist/lute-proxy
```

*(On Windows, use `--output dist/lute-proxy.exe`, or run directly in development with `lute run src/main.luau`.)*

### 2. Configure `config.toml` & `middleware.luau`

Copy the starter templates next to your binary:

```bash
cp templates/config.toml dist/config.toml
cp templates/middleware.luau dist/middleware.luau
```

Edit `dist/config.toml` to set a strong `auth_token`, your `allowed_hosts`, and any `[inject_headers."<host>"]` rules.

### 3. Run & Verify

```bash
cd dist
./lute-proxy
```

Verify the server is listening:

```bash
curl http://127.0.0.1:8080/health
# {"status":"ok"}
```

---

## Roblox Usage Example

### Option 1: Direct `HttpService:RequestAsync`

```luau
local HttpService = game:GetService("HttpService")

local response = HttpService:RequestAsync({
	Url = "https://your-proxy.example.com",
	Method = "GET",
	Headers = {
		["X-Proxy-Auth"] = "your-strong-secret-token",
		["X-Target-Url"] = "https://users.roblox.com/v1/users/1",
	},
})

if response.Success then
	print(HttpService:JSONDecode(response.Body))
end
```

### Option 2: Optional `ProxyClient.luau` Helper

Drop [`roblox/ProxyClient.luau`](./roblox/ProxyClient.luau) into `ServerScriptService` for built-in `pcall` error handling and automatic JSON encoding/decoding:

```luau
local ServerScriptService = game:GetService("ServerScriptService")
local ProxyClient = require(ServerScriptService:WaitForChild("ProxyClient"))

local proxy = ProxyClient.new("https://your-proxy.example.com", "your-strong-secret-token")

local res = proxy:GetAsync("https://httpbin.org/uuid")
if res.Success then
	print("UUID:", res.Data and res.Data.uuid)
end
```

> **Note:** Live Roblox game servers block unencrypted `http://` requests. Always expose Lute Proxy behind an HTTPS endpoint in production.

---

## Project Structure

```text
.
├── src/
│   ├── main.luau           # Core proxy engine (auth, whitelist, forwarding, middleware runner)
│   └── batteries/
│       └── toml.luau       # Bundled TOML parser (@batteries/toml)
├── templates/
│   ├── config.toml         # Starter proxy configuration
│   └── middleware.luau     # Starter Luau middleware (with TTL cache & data diet examples)
├── roblox/
│   └── ProxyClient.luau    # Optional Roblox ServerScriptService client module
├── docs/                   # VitePress documentation site
├── .luaurc                 # Luau type-definition & @batteries alias configuration
└── rokit.toml              # Lute toolchain pin (luau-lang/lute@1.0.0)
```

---

## Documentation

Full documentation is available in [`docs/`](./docs/):

- [Getting Started](./docs/getting-started.md)
- [Configuration](./docs/configuration.md)
- [HTTP API & Errors](./docs/api.md)
- [Middleware](./docs/middleware.md)
- [Roblox Integration](./docs/roblox.md)
- [Deployment & Troubleshooting](./docs/deployment.md)

---

## License

This project is open source. See the repository license for details.
