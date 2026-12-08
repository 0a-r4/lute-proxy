# Roblox Integration

## Enable HTTP Requests

In Roblox Studio, open **Game Settings > Security** and enable **Allow HTTP Requests** (`HttpService.HttpEnabled = true`).

## Option 1: Direct `HttpService:RequestAsync`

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
	local data = HttpService:JSONDecode(response.Body)
	print(data.displayName)
end
```

## Option 2: Using `roblox/ProxyClient.luau`

Copy `roblox/ProxyClient.luau` into `ServerScriptService` and require it from a server script:

```luau
local ServerScriptService = game:GetService("ServerScriptService")
local ProxyClient = require(ServerScriptService:WaitForChild("ProxyClient"))

local proxy = ProxyClient.new("https://your-proxy.example.com", "your-strong-secret-token")

-- GET request
local getRes = proxy:GetAsync("https://httpbin.org/uuid")
if getRes.Success then
	print("UUID:", getRes.Data and getRes.Data.uuid)
else
	warn("GET failed:", getRes.Error)
end

-- POST request (tables are JSON-encoded automatically with Content-Type: application/json)
local postRes = proxy:PostAsync("https://httpbin.org/anything", {
	playerId = 123456,
	action = "purchase",
})
if postRes.Success then
	print("POST body:", postRes.Body)
else
	warn("POST failed:", postRes.Error)
end
```

### `ProxyClient` API

- `ProxyClient.new(proxyUrl: string, authToken: string): ProxyClient`
  - Creates a client instance. Trailing slashes on `proxyUrl` are stripped.
- `ProxyClient:RequestAsync(options: RequestOptions): ProxyResponse`
  - `options`: `{ Url: string, Method: string?, Headers: { [string]: string }?, Body: string? }`
  - Returns `ProxyResponse`: `{ Success: boolean, StatusCode: number, StatusMessage: string, Headers: { [string]: string }, Body: string, Data: any?, Error: string? }`.
  - Wraps `HttpService:RequestAsync` in `pcall` and auto-decodes JSON into `Data` when possible.
- `ProxyClient:GetAsync(targetUrl: string, headers: { [string]: string }?): ProxyResponse`
  - Sends a `GET` request via `RequestAsync`.
- `ProxyClient:PostAsync(targetUrl: string, data: any, headers: { [string]: string }?): ProxyResponse`
  - Sends a `POST` request. If `data` is a table, encodes it with `HttpService:JSONEncode` and sets `Content-Type: application/json` unless already provided.
- `ProxyClient:DecodeJson(body: string): (boolean, any)`
  - Safely decodes a JSON string using `pcall` and `HttpService:JSONDecode`.
