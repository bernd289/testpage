-- testpage for lighttpd's native mod_magnet (no CGI or backend).
local r = lighty.r
local path = r.req_attr["uri.path"]
local method = r.req_attr["request.method"]

r.resp_header["Cache-Control"] = "no-store"
r.resp_header["X-Content-Type-Options"] = "nosniff"
r.resp_header["Referrer-Policy"] = "no-referrer"

local function respond(status, content_type, body)
    r.resp_header["Content-Type"] = content_type
    r.resp_body.add(body)
    return status
end

-- Allow only the documented endpoints, including the shared static stylesheet.
local html = path == "/" or path == "/index.html" or path == "/index.shtml"
if not html and path ~= "/ip.txt" and path ~= "/full.txt"
        and path ~= "/json" and path ~= "/style.css" then
    return respond(404, "text/plain; charset=utf-8", "Not found\n")
end
if method ~= "GET" and method ~= "HEAD" then
    r.resp_header["Allow"] = "GET, HEAD"
    return respond(405, "text/plain; charset=utf-8", "Method not allowed\n")
end
if path == "/style.css" then
    return 0 -- let the exact static alias serve this file
end

-- A fresh diagnostic response must not be bypassed by static-file validators.
for _, header in ipairs({"If-None-Match", "If-Modified-Since", "If-Match",
                         "If-Unmodified-Since", "If-Range", "Range"}) do
    r.req_header[header] = nil
end

local function present(value)
    if value == nil or value == "" then return nil end
    return value
end

local function display(value)
    return present(value) or "(not sent)"
end

local function escape_html(value)
    local entities = {["&"] = "&amp;", ["<"] = "&lt;", [">"] = "&gt;",
                      ['"'] = "&quot;", ["'"] = "&#39;"}
    return (value:gsub("[&<>\"']", entities))
end

-- The shared /json contract uses URI percent escapes, not form encoding.
local function percent_encode(value)
    return (value:gsub("[^A-Za-z0-9._~-]", function(byte)
        return string.format("%%%02X", byte:byte())
    end))
end

local function json_string(value)
    value = present(value)
    if not value then return "null" end
    -- Server-generated values are ASCII. Untrusted values are percent-encoded
    -- before this function is called.
    return '"' .. value:gsub('[%z\1-\31\\"]', function(byte)
        return string.format("\\u%04x", byte:byte())
    end) .. '"'
end

local function json_percent(value)
    return json_string(value and percent_encode(value))
end

local ip = r.req_attr["request.remote-ip"] or ""
local ip_version = ip:find(":", 1, true) and 6 or 4
local remote_port = r.req_attr["request.remote-port"]
local server_port = tonumber(r.req_attr["request.server-port"])
local http_version = r.req_attr["request.protocol"]
local host = present(r.req_header["Host"]) or present(r.req_attr["uri.authority"])
local user_agent = present(r.req_header["User-Agent"])
local connection = present(r.req_header["Connection"])
local accept_language = present(r.req_header["Accept-Language"])
local accept = present(r.req_header["Accept"])

-- Reading req_env asks mod_magnet to initialize native TLS environment values.
-- The hosting example uses mod_openssl, which exposes these three variables.
-- Do not infer the original TLS connection from a forwarded header.
local tls_version = present(r.req_env["SSL_PROTOCOL"])
local tls_cipher = tls_version and present(r.req_env["SSL_CIPHER"])
local tls_key_size = tls_version and present(r.req_env["SSL_CIPHER_USEKEYSIZE"])
local tls_enabled = tls_version ~= nil

if path == "/ip.txt" then
    return respond(200, "text/plain; charset=utf-8", ip)
end

if path == "/json" then
    local body = string.format([[
{
  "client_ip": %s,
  "ip_version": %d,
  "server_port": %s,
  "http_version": %s,
  "tls": {
    "enabled": %s,
    "version": %s,
    "cipher": %s,
    "sni_percent_encoded": null
  },
  "request_percent_encoded": {
    "host": %s,
    "method": %s,
    "user_agent": %s,
    "connection": %s,
    "accept_language": %s,
    "accept": %s
  }
}
]], json_string(ip), ip_version, server_port and tostring(server_port) or "null",
        json_string(http_version), tostring(tls_enabled),
        json_string(tls_version), json_string(tls_cipher),
        json_percent(host), json_percent(method), json_percent(user_agent),
        json_percent(connection), json_percent(accept_language), json_percent(accept))
    return respond(200, "application/json", body)
end

local tls = "unencrypted"
if tls_enabled then
    tls = tls_version .. " (" .. (tls_cipher or "(not available)")
        .. (tls_key_size and (" " .. tls_key_size .. "bit") or "") .. ") encrypted"
end
local now = os.time()
local local_time = os.date("%Y-%m-%d %H:%M:%S %z", now)
local utc_time = os.date("!%Y-%m-%d %H:%M:%S UTC", now)

if path == "/full.txt" then
    local body = string.format([[
%s IPv%d request
from %s:%s (reverse DNS unavailable)
to %s (port %s)
at Local Time: %s, GMT: %s
using %s
with %s using request-method %s on %s connection
preferring %s
while generally accepting %s
]], tls, ip_version, ip, display(remote_port), display(host),
        server_port or "(not available)", local_time, utc_time,
        display(user_agent), display(http_version), display(method),
        display(connection), display(accept_language), display(accept))
    return respond(200, "text/plain; charset=utf-8", body)
end

local template = [[
<!doctype html>
<html lang="en">
<head>
	<meta charset="UTF-8">
	<meta name="viewport" content="width=device-width, initial-scale=1">
	<title>{{host}}</title>
	<link rel="stylesheet" href="style.css">
</head>
<body>
	<main aria-label="Connection diagnostics">
		<p>
			<span class="{{tls_class}}">{{tls}}</span>
			<span class="{{ip_class}}">IPv{{ip_version}}</span>
			request
		</p>
		<p>
			from
			<span class="mark_blue">
				<a class="mark_blue" href="https://apps.db.ripe.net/db-web-ui/query?searchtext={{ip_url}}">{{ip}}</a>:{{remote_port}}
			</span>
			(reverse DNS unavailable)
		</p>
		<p>
			to <span class="mark_blue"><b>{{host}}</b></span> (port {{server_port}})
		</p>
		<p>
			at
			<span class="mark_blue">{{local_time}} ({{utc_time}})</span>
		</p>
		<p>
			using
			<span class="mark_blue">{{user_agent}}</span>
		</p>
		<p>
			with
			<span class="mark_blue">{{http_version}}</span>
			using request-method
			<span class="mark_blue">{{method}}</span>
			on
			<span class="mark_blue">{{connection}}</span>
			connection
		</p>
		<p>
			preferring
			<span class="mark_blue">{{accept_language}}</span>
		</p>
		<p>
			while generally accepting
			<span class="mark_blue">{{accept}}</span>
		</p>
		<p class="output-links">
			<a class="mark_blue" href="full.txt">full.txt</a> | <a class="mark_blue" href="ip.txt">ip.txt</a> | <a class="mark_blue" href="json">JSON</a>
		</p>
	</main>
	<footer class="source-footer"><a href="https://github.com/bernd289/testpage">Source on GitHub</a></footer>
</body>
</html>
]]
local values = {
    host = display(host), tls_class = tls_enabled and "mark_green" or "mark_red",
    tls = tls, ip_class = ip_version == 6 and "mark_green" or "mark_red",
    ip_version = ip_version, ip_url = percent_encode(ip), ip = ip,
    remote_port = display(remote_port), server_port = server_port or "(not available)",
    local_time = local_time, utc_time = utc_time, user_agent = display(user_agent),
    http_version = display(http_version), method = display(method),
    connection = display(connection), accept_language = display(accept_language),
    accept = display(accept)
}
local body = template:gsub("{{([%w_]+)}}", function(key)
    return escape_html(tostring(assert(values[key])))
end)
return respond(200, "text/html; charset=utf-8", body)
