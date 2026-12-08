# Getting Started

## 1. Download a Release

Download the `.zip` archive for your OS from [GitHub Releases](https://github.com/0a-r4/lute-proxy/releases) and extract it. The archive contains:

- `lute-proxy` (or `lute-proxy.exe` on Windows)
- `config.toml`
- `middleware.luau`

## 2. Configure `config.toml`

Open `config.toml` and set a strong `auth_token` and your `allowed_hosts`:

```toml
port = 8080
auth_token = "replace-with-a-strong-secret-token"

allowed_hosts = [
    "httpbin.org",
    "api.openai.com",
]
```

## 3. Run and Verify

Start the binary:

```bash
./lute-proxy
```

On Windows:

```powershell
.\lute-proxy.exe
```

Verify the server is listening:

```bash
curl http://localhost:8080/health
```

Expected output:

```json
{"status":"ok"}
```

## Build from Source (Optional)

Requires [Rokit](https://github.com/rojo-rbx/rokit) (pinned to `luau-lang/lute@1.0.0` in `rokit.toml`):

```bash
rokit install && lute compile src/main.luau --output dist/lute-proxy
```

On Windows:

```powershell
rokit install; lute compile src/main.luau --output dist/lute-proxy.exe
```
