--!strict
-- lute-proxy Core Engine (Step 2: Middleware Pipeline)
-- Pure Luau programmable API proxy gateway powered by Lute (@lute/net, @std/fs, @std/json)

local fs = require("@std/fs")
local json = require("@std/json")
local luau = require("@std/luau")
local path = require("@std/path")
local process = require("@std/process")
local client = require("@lute/net/client")
local server = require("@lute/net/server")
local toml = require("@batteries/toml")

export type HeaderMap = { [string]: string }

export type MiddlewareRequest = {
	method: string,
	url: string,
	headers: HeaderMap,
	body: string?,
}

export type MiddlewareResponse = {
	status: number,
	headers: HeaderMap,
	body: string,
}

export type MiddlewareModule = {
	onRequest: ((req: MiddlewareRequest) -> (MiddlewareRequest?, MiddlewareResponse?))?,
	onResponse: ((req: MiddlewareRequest, res: MiddlewareResponse) -> MiddlewareResponse?)?,
}

export type ProxyConfig = {
	port: number,
	authToken: string,
	allowedHosts: { [string]: boolean },
	injectHeaders: { [string]: HeaderMap },
}

export type ParsedUrl = {
	scheme: string,
	host: string,
	port: string?,
	normalizedUrl: string,
}

-- Proxy internal & hop-by-hop headers that MUST NOT be forwarded upstream
local STRIPPED_REQUEST_HEADERS: { [string]: boolean } = {
	["x-proxy-auth"] = true,
	["x-target-url"] = true,
	["host"] = true,
	["connection"] = true,
	["keep-alive"] = true,
	["proxy-authenticate"] = true,
	["proxy-authorization"] = true,
	["proxy-connection"] = true,
	["te"] = true,
	["trailer"] = true,
	["transfer-encoding"] = true,
	["upgrade"] = true,
	["content-length"] = true,
	["accept-encoding"] = true,
}

local STRIPPED_RESPONSE_HEADERS: { [string]: boolean } = {
	["connection"] = true,
	["keep-alive"] = true,
	["transfer-encoding"] = true,
	["content-length"] = true,
	["content-encoding"] = true,
}

local function jsonError(status: number, errorCode: string, message: string): server.ServerResponse
	return {
		status = status,
		headers = {
			["Content-Type"] = "application/json",
		},
		body = json.serialize({
			error = errorCode,
			message = message,
		}),
	}
end

local function normalizeHeaders(headers: HeaderMap): HeaderMap
	local normalized: HeaderMap = {}
	for key, value in headers do
		normalized[string.lower(key)] = value
	end
	return normalized
end

local function getHeader(headers: HeaderMap, targetName: string): string?
	local lowerTarget = string.lower(targetName)
	local exactLower = headers[lowerTarget]
	if exactLower ~= nil then
		return exactLower
	end

	local exact = headers[targetName]
	if exact ~= nil then
		return exact
	end

	for key, value in headers do
		if string.lower(key) == lowerTarget then
			return value
		end
	end

	return nil
end

local function resolveRuntimeFile(filename: string): string?
	if fs.exists(filename) then
		return filename
	end

	local execDir = path.dirname(process.execPath())
	local besideExec = path.format(path.join(execDir, filename))
	if fs.exists(besideExec) then
		return besideExec
	end

	local inTemplates = path.format(path.join("templates", filename))
	if fs.exists(inTemplates) then
		return inTemplates
	end

	local inExecTemplates = path.format(path.join(execDir, "templates", filename))
	if fs.exists(inExecTemplates) then
		return inExecTemplates
	end

	return nil
end

local function loadConfig(configFilename: string): ProxyConfig
	local resolvedPath = resolveRuntimeFile(configFilename)
	if resolvedPath == nil then
		error("Configuration file not found: " .. configFilename)
	end

	print("[lute-proxy] Loaded config: " .. resolvedPath)
	local raw = fs.readFileToString(resolvedPath)
	local parsed = toml.deserialize(raw)

	local port = parsed.port
	if type(port) ~= "number" or port < 1 or port > 65535 then
		error("Invalid 'port' in config.toml (expected number 1..65535)")
	end

	local authToken = parsed.auth_token
	if type(authToken) ~= "string" or authToken == "" then
		error("Invalid 'auth_token' in config.toml (expected non-empty string)")
	end

	local allowedHostsList = parsed.allowed_hosts
	if type(allowedHostsList) ~= "table" then
		error("Invalid 'allowed_hosts' in config.toml (expected array of host strings)")
	end

	local allowedHosts: { [string]: boolean } = {}
	for _, host in allowedHostsList do
		if type(host) == "string" and host ~= "" then
			allowedHosts[string.lower(host)] = true
		end
	end

	local injectHeaders: { [string]: HeaderMap } = {}
	if type(parsed.inject_headers) == "table" then
		for hostKey, headerTable in parsed.inject_headers do
			if type(hostKey) == "string" and type(headerTable) == "table" then
				local normalizedMap: HeaderMap = {}
				for hName, hVal in headerTable do
					if type(hName) == "string" and type(hVal) == "string" then
						normalizedMap[hName] = hVal
					end
				end
				injectHeaders[string.lower(hostKey)] = normalizedMap
			end
		end
	end

	return {
		port = math.floor(port),
		authToken = authToken,
		allowedHosts = allowedHosts,
		injectHeaders = injectHeaders,
	}
end

local function parseTargetUrl(rawUrl: string?): ParsedUrl?
	if rawUrl == nil or rawUrl == "" then
		return nil
	end

	-- Reject whitespace or control characters
	if string.match(rawUrl, "[%s%c]") then
		return nil
	end

	local scheme, rest = string.match(rawUrl, "^([Hh][Tt][Tt][Pp][Ss]?)://(.+)$")
	if scheme == nil or rest == nil or rest == "" then
		return nil
	end
	local lowerScheme = string.lower(scheme)

	-- Split authority from path/query/fragment
	local authority, tail = string.match(rest, "^([^/?#]+)(.*)$")
	if authority == nil or authority == "" then
		return nil
	end

	-- Reject userinfo (e.g. https://discord.com@evil.com) to prevent host confusion
	if string.find(authority, "@", 1, true) ~= nil then
		return nil
	end

	local host: string? = nil
	local port: string? = nil

	if string.sub(authority, 1, 1) == "[" then
		-- IPv6 literal: [::1] or [::1]:8080
		local ipv6Host, ipv6Port = string.match(authority, "^(%[[^%]]+%]):?(.*)$")
		if ipv6Host == nil then
			return nil
		end
		host = ipv6Host
		if ipv6Port ~= nil and ipv6Port ~= "" then
			if not string.match(ipv6Port, "^%d+$") then
				return nil
			end
			port = ipv6Port
		end
	else
		local parsedHost, parsedPort = string.match(authority, "^([^:]+):?(.*)$")
		if parsedHost == nil or parsedHost == "" then
			return nil
		end
		host = parsedHost
		if parsedPort ~= nil and parsedPort ~= "" then
			if not string.match(parsedPort, "^%d+$") then
				return nil
			end
			local portNum = tonumber(parsedPort)
			if portNum == nil or portNum < 1 or portNum > 65535 then
				return nil
			end
			port = parsedPort
		end
	end

	if host == nil or host == "" then
		return nil
	end

	return {
		scheme = lowerScheme,
		host = host,
		port = port,
		normalizedUrl = lowerScheme .. "://" .. authority .. (tail or ""),
	}
end

local function authenticateRequest(headers: HeaderMap, expectedToken: string): boolean
	local provided = getHeader(headers, "X-Proxy-Auth")
	if provided == nil then
		return false
	end
	return provided == expectedToken
end

local function isHostAllowed(host: string, allowedHosts: { [string]: boolean }): boolean
	return allowedHosts[string.lower(host)] == true
end

local function createMiddlewareEnv(): { [any]: any }
	local builtinModules: { [string]: any } = {
		["@std/fs"] = fs,
		["@std/json"] = json,
		["@std/path"] = path,
		["@std/process"] = process,
		["@std/luau"] = luau,
		["@lute/net/client"] = client,
		["@std/net"] = client,
	}

	local env: { [any]: any } = setmetatable({
		require = function(moduleId: string): any
			local builtin = builtinModules[moduleId]
			if builtin ~= nil then
				return builtin
			end
			return (require :: any)(moduleId)
		end,
	}, { __index = _G }) :: any

	return env
end

local function loadMiddleware(): MiddlewareModule?
	local resolvedPath = resolveRuntimeFile("middleware.luau")
	if resolvedPath == nil then
		print("[lute-proxy] middleware.luau not found; running in pass-through mode.")
		return nil
	end

	local readOk, sourceOrErr = pcall(fs.readFileToString, resolvedPath)
	if not readOk then
		print("[lute-proxy] ERROR: Failed to read middleware.luau (falling back to pass-through mode):")
		print("  " .. tostring(sourceOrErr))
		return nil
	end

	local compileOk, bytecodeOrErr = pcall(luau.compile, sourceOrErr :: string)
	if not compileOk then
		print("[lute-proxy] ERROR: Syntax/compile error in middleware.luau (falling back to pass-through mode):")
		print("  " .. tostring(bytecodeOrErr))
		return nil
	end

	local mwEnv = createMiddlewareEnv()
	local loadOk, chunkOrErr = pcall(function()
		return luau.load(bytecodeOrErr :: luau.Bytecode, "@middleware.luau", mwEnv)
	end)
	if not loadOk then
		print("[lute-proxy] ERROR: Failed to load middleware.luau bytecode (falling back to pass-through mode):")
		print("  " .. tostring(chunkOrErr))
		return nil
	end

	local execOk, moduleOrErr = pcall(chunkOrErr :: () -> any)
	if not execOk then
		print("[lute-proxy] ERROR: Runtime error while initializing middleware.luau (falling back to pass-through mode):")
		print("  " .. tostring(moduleOrErr))
		return nil
	end

	if type(moduleOrErr) ~= "table" then
		print("[lute-proxy] ERROR: middleware.luau must return a module table (falling back to pass-through mode).")
		return nil
	end

	print("[lute-proxy] Loaded external middleware: " .. resolvedPath)
	return moduleOrErr :: MiddlewareModule
end

local function stripRequestHeaders(incomingHeaders: HeaderMap): HeaderMap
	local cleaned: HeaderMap = {}
	for key, value in incomingHeaders do
		local lowerKey = string.lower(key)
		if not STRIPPED_REQUEST_HEADERS[lowerKey] then
			cleaned[lowerKey] = value
		end
	end
	return cleaned
end

local function applyInjectHeaders(
	headers: HeaderMap,
	host: string,
	injectHeadersByHost: { [string]: HeaderMap }
): HeaderMap
	local outbound: HeaderMap = {}
	local lowerKeyToOriginal: { [string]: string } = {}

	for key, value in headers do
		local lowerKey = string.lower(key)
		if not STRIPPED_REQUEST_HEADERS[lowerKey] then
			outbound[key] = value
			lowerKeyToOriginal[lowerKey] = key
		end
	end

	local hostInjections = injectHeadersByHost[string.lower(host)]
	if hostInjections ~= nil then
		for injectKey, injectValue in hostInjections do
			local lowerInjectKey = string.lower(injectKey)
			local existingKey = lowerKeyToOriginal[lowerInjectKey]
			if existingKey ~= nil and existingKey ~= injectKey then
				outbound[existingKey] = nil
			end
			outbound[injectKey] = injectValue
			lowerKeyToOriginal[lowerInjectKey] = injectKey
		end
	end

	-- Prevent upstream compressed (gzip/br) responses that would break middleware JSON parsing
	local existingAcceptEncoding = lowerKeyToOriginal["accept-encoding"]
	if existingAcceptEncoding ~= nil and existingAcceptEncoding ~= "Accept-Encoding" then
		outbound[existingAcceptEncoding] = nil
	end
	outbound["Accept-Encoding"] = "identity"

	return outbound
end

local function sanitizeResponseHeaders(headers: HeaderMap): HeaderMap
	local cleaned: HeaderMap = {}
	for key, value in headers do
		if not STRIPPED_RESPONSE_HEADERS[string.lower(key)] then
			cleaned[key] = value
		end
	end
	return cleaned
end

local function forwardRequest(
	targetUrl: string,
	method: string,
	headers: HeaderMap,
	body: string?
): client.Response
	local requestBody: string? = nil
	if body ~= nil and body ~= "" then
		requestBody = body
	end

	return client.request(targetUrl, {
		method = method,
		headers = headers,
		body = requestBody,
	})
end

local function runMiddlewareOnRequest(
	middleware: MiddlewareModule?,
	req: MiddlewareRequest
): (boolean, MiddlewareRequest, MiddlewareResponse?)
	if middleware == nil or middleware.onRequest == nil then
		return true, req, nil
	end

	local onRequestFn = middleware.onRequest
	local ok, modifiedOrErr, earlyResponse = pcall(function(): (MiddlewareRequest?, MiddlewareResponse?)
		return onRequestFn(req)
	end)

	if not ok then
		print("[lute-proxy] Middleware onRequest error:\n" .. debug.traceback(tostring(modifiedOrErr), 2))
		return false, req, nil
	end

	local nextReq = if modifiedOrErr ~= nil then modifiedOrErr else req
	return true, nextReq, earlyResponse
end

local function runMiddlewareOnResponse(
	middleware: MiddlewareModule?,
	req: MiddlewareRequest,
	res: MiddlewareResponse
): (boolean, MiddlewareResponse)
	if middleware == nil or middleware.onResponse == nil then
		return true, res
	end

	local onResponseFn = middleware.onResponse
	local ok, modifiedOrErr = pcall(function(): MiddlewareResponse?
		return onResponseFn(req, res)
	end)

	if not ok then
		print("[lute-proxy] Middleware onResponse error:\n" .. debug.traceback(tostring(modifiedOrErr), 2))
		return false, res
	end

	local nextRes = if modifiedOrErr ~= nil then modifiedOrErr else res
	return true, nextRes
end

local function handleRequest(
	request: server.ReceivedRequest,
	config: ProxyConfig,
	middleware: MiddlewareModule?
): server.ServerResponse
	-- 0. Cloud Healthcheck Route (bypasses auth)
	if string.upper(request.method) == "GET" and request.path == "/health" then
		return {
			status = 200,
			headers = {
				["Content-Type"] = "application/json",
			},
			body = '{"status":"ok"}',
		}
	end

	local normalizedHeaders = normalizeHeaders(request.headers)

	-- 1. Security Layer: Auth -> Target URL -> Strict Host Whitelist -> Header Stripping
	if not authenticateRequest(normalizedHeaders, config.authToken) then
		return jsonError(401, "Unauthorized", "Missing or invalid X-Proxy-Auth token")
	end

	local rawTargetUrl = getHeader(normalizedHeaders, "x-target-url")
	local parsedTarget = parseTargetUrl(rawTargetUrl)
	if parsedTarget == nil then
		return jsonError(400, "BadRequest", "Missing or invalid X-Target-Url header")
	end

	if not isHostAllowed(parsedTarget.host, config.allowedHosts) then
		return jsonError(403, "Forbidden", "Target host is not in allowed_hosts: " .. parsedTarget.host)
	end

	local strippedHeaders = stripRequestHeaders(normalizedHeaders)
	local mwReq: MiddlewareRequest = {
		method = request.method,
		url = parsedTarget.normalizedUrl,
		headers = strippedHeaders,
		body = if request.body ~= "" then request.body else nil,
	}

	-- 2. Pre-request Hook: middleware.onRequest(req)
	local reqOk, updatedReq, earlyResponse = runMiddlewareOnRequest(middleware, mwReq)
	if not reqOk then
		return jsonError(500, "InternalServerError", "Middleware onRequest execution failed")
	end

	if earlyResponse ~= nil then
		return {
			status = earlyResponse.status or 200,
			headers = sanitizeResponseHeaders(earlyResponse.headers or {}),
			body = earlyResponse.body or "",
		}
	end

	-- 3. Forwarding Layer: API Key Injection -> Upstream HTTP Request
	local outboundHeaders = applyInjectHeaders(updatedReq.headers, parsedTarget.host, config.injectHeaders)
	local upstreamOk, upstreamOrErr = pcall(
		forwardRequest,
		updatedReq.url,
		updatedReq.method,
		outboundHeaders,
		updatedReq.body
	)
	if not upstreamOk then
		print("[lute-proxy] Upstream request error:", upstreamOrErr)
		return jsonError(502, "BadGateway", "Upstream request failed: " .. tostring(upstreamOrErr))
	end

	local upstreamResponse = upstreamOrErr :: client.Response
	local mwRes: MiddlewareResponse = {
		status = upstreamResponse.status,
		headers = sanitizeResponseHeaders(upstreamResponse.headers),
		body = upstreamResponse.body,
	}

	-- 4. Post-response Hook: middleware.onResponse(req, res)
	local resOk, finalRes = runMiddlewareOnResponse(middleware, updatedReq, mwRes)
	if not resOk then
		return jsonError(500, "InternalServerError", "Middleware onResponse execution failed")
	end

	return {
		status = finalRes.status,
		headers = sanitizeResponseHeaders(finalRes.headers),
		body = finalRes.body,
	}
end

local function main()
	local config = loadConfig("config.toml")
	local middleware = loadMiddleware()

	local runningServer = server.serve({
		hostname = "0.0.0.0",
		port = config.port,
		handler = function(request: server.ReceivedRequest): server.ServerResponse
			local ok, result = pcall(handleRequest, request, config, middleware)
			if not ok then
				print("[lute-proxy] Unexpected handler error:", result)
				return jsonError(500, "InternalServerError", "Internal proxy error")
			end
			return result
		end,
	})

	print(string.format("[lute-proxy] Listening on http://%s:%d", runningServer.hostname, runningServer.port))
end

main()