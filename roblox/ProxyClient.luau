--!strict
-- ProxyClient.luau
-- Roblox Studio ServerScriptService용 lute-proxy 연동 클라이언트 모듈
-- 주의: 이 모듈은 Roblox 서버 환경(HttpService)에서 실행됩니다.

local HttpService = game:GetService("HttpService")

export type RequestOptions = {
	Url: string,
	Method: string?,
	Headers: { [string]: string }?,
	Body: string?,
}

export type ProxyResponse = {
	Success: boolean,
	StatusCode: number,
	StatusMessage: string,
	Headers: { [string]: string },
	Body: string,
	Data: any?,
	Error: string?,
}

local ProxyClient = {}
ProxyClient.__index = ProxyClient

export type ProxyClient = typeof(setmetatable(
	{} :: {
		_proxyUrl: string,
		_authToken: string,
	},
	ProxyClient
))

function ProxyClient.new(proxyUrl: string, authToken: string): ProxyClient
	assert(type(proxyUrl) == "string" and proxyUrl ~= "", "proxyUrl must be a non-empty string")
	assert(type(authToken) == "string" and authToken ~= "", "authToken must be a non-empty string")

	local normalizedUrl = string.gsub(proxyUrl, "/+$", "")
	local self = setmetatable({
		_proxyUrl = normalizedUrl,
		_authToken = authToken,
	}, ProxyClient)

	return self
end

function ProxyClient:DecodeJson(body: string): (boolean, any)
	if type(body) ~= "string" or body == "" then
		return false, nil
	end
	return pcall(function()
		return HttpService:JSONDecode(body)
	end)
end

local function cloneHeaders(headers: { [string]: string }?): { [string]: string }
	local copy: { [string]: string } = {}
	if headers ~= nil then
		for k, v in pairs(headers) do
			copy[k] = v
		end
	end
	return copy
end

local function hasHeaderCaseInsensitive(headers: { [string]: string }, target: string): boolean
	local lowerTarget = string.lower(target)
	for k in pairs(headers) do
		if string.lower(k) == lowerTarget then
			return true
		end
	end
	return false
end

function ProxyClient:RequestAsync(options: RequestOptions): ProxyResponse
	assert(type(options) == "table" and type(options.Url) == "string" and options.Url ~= "", "options.Url is required")

	local outboundHeaders = cloneHeaders(options.Headers)
	outboundHeaders["X-Proxy-Auth"] = self._authToken
	outboundHeaders["X-Target-Url"] = options.Url

	local requestPayload = {
		Url = self._proxyUrl,
		Method = options.Method or "GET",
		Headers = outboundHeaders,
		Body = options.Body,
	}

	local ok, responseOrErr = pcall(function()
		return HttpService:RequestAsync(requestPayload)
	end)

	if not ok then
		return {
			Success = false,
			StatusCode = 0,
			StatusMessage = "HttpService Error",
			Headers = {},
			Body = "",
			Data = nil,
			Error = tostring(responseOrErr),
		}
	end

	local res = responseOrErr :: {
		Success: boolean,
		StatusCode: number,
		StatusMessage: string,
		Headers: { [string]: string },
		Body: string,
	}

	local decodedData: any = nil
	local jsonOk, parsed = self:DecodeJson(res.Body)
	if jsonOk then
		decodedData = parsed
	end

	local errorMessage: string? = nil
	if not res.Success then
		if type(decodedData) == "table" and decodedData.message ~= nil then
			errorMessage = string.format("[%d] %s", res.StatusCode, tostring(decodedData.message))
		else
			errorMessage = string.format("[%d] %s", res.StatusCode, res.StatusMessage)
		end
	end

	return {
		Success = res.Success,
		StatusCode = res.StatusCode,
		StatusMessage = res.StatusMessage,
		Headers = res.Headers,
		Body = res.Body,
		Data = decodedData,
		Error = errorMessage,
	}
end

function ProxyClient:GetAsync(targetUrl: string, headers: { [string]: string }?): ProxyResponse
	return self:RequestAsync({
		Url = targetUrl,
		Method = "GET",
		Headers = headers,
	})
end

function ProxyClient:PostAsync(targetUrl: string, data: any, headers: { [string]: string }?): ProxyResponse
	local outboundHeaders = cloneHeaders(headers)
	local bodyString: string? = nil

	if type(data) == "table" then
		bodyString = HttpService:JSONEncode(data)
		if not hasHeaderCaseInsensitive(outboundHeaders, "Content-Type") then
			outboundHeaders["Content-Type"] = "application/json"
		end
	elseif data ~= nil then
		bodyString = tostring(data)
	end

	return self:RequestAsync({
		Url = targetUrl,
		Method = "POST",
		Headers = outboundHeaders,
		Body = bodyString,
	})
end

return ProxyClient

--[[
================================================================================
Roblox Studio ServerScriptService 사용 예제
================================================================================

local ServerScriptService = game:GetService("ServerScriptService")
local ProxyClient = require(ServerScriptService:WaitForChild("ProxyClient"))

-- 1. 프록시 클라이언트 초기화 (실제 운영 시 authToken은 Secrets 또는 안전한 서버 설정으로 관리)
local proxy = ProxyClient.new(
	"http://127.0.0.1:8080",
	"change-me-to-a-strong-secret-token"
)

-- 2. GET 요청 예제 (미들웨어 캐시 확인 가능)
local getRes = proxy:GetAsync("https://httpbin.org/uuid")
if getRes.Success then
	print("UUID:", getRes.Data and getRes.Data.uuid)
	print("X-Cache:", getRes.Headers["x-cache"] or getRes.Headers["X-Cache"])
else
	warn("GET 실패:", getRes.Error)
end

-- 3. POST 요청 예제 (테이블 자동 JSON 인코딩)
local postRes = proxy:PostAsync("https://httpbin.org/anything", {
	playerId = 123456,
	action = "purchase",
})
if postRes.Success then
	print("POST 응답:", postRes.Body)
else
	warn("POST 실패:", postRes.Error)
end
--]]
