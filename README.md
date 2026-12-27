# testpage

this is an alternative to http://test.schrimpe.de/

## Setup

### HAProxy

[HAProxy](https://www.haproxy.org/) can serve testpage using native [`http-request return`](https://docs.haproxy.org/3.4/configuration.html#4-http-request%20return) rules and log-format templates (`lf-file`). Use HAProxy 3.4 or newer with OpenSSL 3.0+ (tested with HAProxy 3.4.11 / OpenSSL 3.5.10). No backend server, Lua script or additional container is needed.

1. Place the repository at `/var/www/testpage` or change the file paths in [`haproxy/haproxy.cfg`](haproxy/haproxy.cfg).
2. Supply your TLS certificate chain and matching private key in a PEM file at `/etc/haproxy/testpage.pem` or change the certificate path in the two HTTPS bind directives. Remove both HTTPS bind directives for HTTP-only testing.
3. Validate and start (or reload) HAProxy with the supplied configuration. It is a standalone example with dedicated IPv4 and IPv6 listeners on ports 80 and 443; adapt the frontend/listeners if integrating testpage into an existing installation. No host routing is enabled by default.

   ```shell
   haproxy -c -f /var/www/testpage/haproxy/haproxy.cfg
   ```

The example supports `/`, `/index.html`, `/index.shtml`, `/ip.txt`, `/full.txt`, `/json`, and the shared `/style.css`, with explicit allowlisted paths and GET/HEAD methods. All other paths return 404. Generated responses are marked `Cache-Control: no-store`, and HTML values are escaped in text contexts. The JSON endpoint follows the percent-encoded schema below. Template files are read when HAProxy loads the configuration; reload after changing them. Native response generation is bounded by the configured buffer size; very large client headers may exceed the available response space.

The client IP is HAProxy's `src` (the direct connection in the example); arbitrary X-Forwarded-For headers are not trusted. IPv4 and IPv6 are bound separately so that IPv4 clients are not represented as IPv4-mapped IPv6 addresses. The local listening address is never shown. TLS diagnostics refer to TLS terminating at HAProxy: TLS version, cipher, SNI, negotiated key exchange group (including hybrid groups when supported by the TLS library), ALPN, and session resumption. Reverse DNS and ECH status are not displayed. The example uses HTTP/1.x and HTTP/2; it does not configure HTTP/3.

### Apache

1. Enable [mod_include](https://httpd.apache.org/docs/2.4/mod/mod_include.html) (SSI). The supplied `apache/.htaccess` enables SSI with `IncludesNOEXEC`: the page can read variables but does not need SSI command execution. Enable the usual `mod_mime`, `mod_dir` and `mod_alias` modules, plus `mod_headers` for the diagnostic cache-control and JSON content-type protection headers.

2. Point each testpage virtual host at the `apache/` subdirectory. Existing installations must update their document root after upgrading; the public URLs stay the same. Alias the shared stylesheet from the repository root. Enable reverse DNS lookups only in the virtual host(s) serving testpage. Leave the main server's `HostnameLookups` setting at its default (`Off`) to avoid extra DNS lookups for unrelated sites.

   Add the following inside each testpage HTTP or HTTPS virtual host, adjusting the directory to match your document root:

   ```apache
   DocumentRoot "/var/www/testpage/apache"
   HostnameLookups On

   Alias "/style.css" "/var/www/testpage/style.css"
   <Directory "/var/www/testpage">
       <Files "style.css">
           Require all granted
       </Files>
   </Directory>

   <Directory "/var/www/testpage/apache">
       Require all granted
       AllowOverride FileInfo Indexes Options=IncludesNOEXEC
   </Directory>
   ```

   The lookup populates `REMOTE_HOST` when a reverse DNS name is available. See [HostnameLookups](https://httpd.apache.org/docs/2.4/mod/core.html#hostnamelookups).

3. For HTTPS, enable `mod_ssl`, configure the TLS certificate and key as usual, and add this inside the testpage HTTPS virtual host:

   ```apache
   SSLOptions +StdEnvVars
   ```

   This makes the TLS details used by the SSI templates available: `SSL_PROTOCOL`, `SSL_CIPHER` and `SSL_CIPHER_USEKEYSIZE`. `HTTPS` and `SSL_TLS_SNI` do not require `StdEnvVars` (SNI may be empty if the client did not send it). These fields describe TLS terminating at Apache, not a connection terminated by an upstream proxy. See [SSLOptions](https://httpd.apache.org/docs/2.4/mod/mod_ssl.html#ssloptions).

### Nginx

Nginx uses its native [SSI module](https://nginx.org/en/docs/http/ngx_http_ssi_module.html), which is built by default (check `nginx -V` for `--without-http_ssi_module`). No `http_sub_module` or string replacements are required.

The SSI conditional syntax differs between Apache and Nginx, so the Nginx-specific templates are in `nginx/`. Set the document root to that directory, keeping the public URLs `/`, `/index.shtml`, `/ip.txt` and `/full.txt` unchanged. The shared stylesheet remains in the repository root.

Example site configuration (inside the `http` context; adapt the hostname, repository directory and certificate paths):

```nginx
geo $ipversion {
    0.0.0.0/0 IPv4;
    ::/0 IPv6;
}

server {
    server_name .test.example.com;

    listen 80;
    listen [::]:80;
    listen 443 ssl;
    listen [::]:443 ssl;
    ssl_certificate /path/to/fullchain.pem;
    ssl_certificate_key /path/to/privkey.pem;
    http2 on;

    root /var/www/testpage/nginx;
    index index.shtml;

    types {
        text/html shtml;
        text/plain txt;
        text/css css;
    }

    expires off;
    etag off;
    if_modified_since off;
    add_header Cache-Control "no-store, no-cache, max-age=0, must-revalidate" always;
    add_header Pragma "no-cache" always;
    add_header Expires "Thu, 01 Jan 1970 00:00:00 GMT" always;
    add_header X-Content-Type-Options nosniff always;

    location / {
        ssi on;
        ssi_types text/plain;
    }

    location = /json {
        default_type application/json;
        ssi on;
        ssi_types application/json;
    }

    location = /style.css {
        alias /var/www/testpage/style.css;
    }
}
```

The example uses `http2 on` (Nginx 1.25.1+ with the HTTP/2 module). On older Nginx versions, use the `http2` parameter on the TLS `listen` directives instead, or omit HTTP/2 if the module is unavailable.

SSI automatically processes HTML; `ssi_types text/plain` also enables it for both text endpoints. HTML values are entity-encoded, including request headers, while the text endpoints return plain text without HTML encoding. The Nginx templates omit TLS cipher key length and indicate that reverse DNS is unavailable because Nginx does not provide equivalent built-in variables for these fields.

#### TLS diagnostics

The HTML page and `/full.txt` report the parameters of the TLS connection terminated at Nginx (not a TLS connection at a preceding CDN or proxy). These additional diagnostics use [Nginx's built-in SSL variables](https://nginx.org/en/docs/http/ngx_http_ssl_module.html#variables):

- **Key exchange**: `$ssl_curve` (Nginx 1.21.5+, OpenSSL 3.0+), the negotiated group, not the list advertised by the client. A hybrid group such as X25519MLKEM768 indicates hybrid post-quantum key exchange, not post-quantum authentication; older builds may report a group as a hexadecimal identifier. The three standardized ECDHE-MLKEM hybrid groups defined in [RFC 10024](https://www.rfc-editor.org/rfc/rfc10024.html) are also labelled by name when returned as their numeric identifiers.
- **ALPN**: `$ssl_alpn_protocol` (Nginx 1.21.4+), the protocol selected in the TLS handshake, if any.
- **Session resumed**: `$ssl_session_reused` (Nginx 1.5.11+), reported as true for a resumed TLS session and false for a new one.
- **ECH status**: `$ssl_ech_status` (Nginx 1.29.4+, OpenSSL 4.0+). `SUCCESS` indicates accepted ECH; `GREASE` is not accepted ECH. Other possible results are `FAILED`, `BACKEND` and `NOT_TRIED`, displayed as reported by Nginx.

Missing or empty variables are shown as unavailable (ALPN may simply not have been negotiated). Older Nginx/OpenSSL versions continue to work without changing the site configuration. The diagnostics do not enable ECH, PQC or any other TLS setting by themselves.

#### Cache protection

Diagnostic responses contain request-specific data such as the client's IP address. The example disables caching for this site, including the plain-text and JSON endpoints.

The `no-store` directive instructs browsers and shared caches not to store these responses. The other directives retain compatibility with older clients and prevent inherited expiry settings or static-file validators from interfering with the diagnostic output. If you also configure `add_header` in a nested location, ensure the cache headers are still inherited or repeat them there; retain any required security headers defined at a higher level. Disable caching for this site at any reverse proxy or CDN that overrides the origin's cache policy.

After validating your configuration with `nginx -t` and reloading Nginx, check the response headers (substitute your own hostname):

```shell
for path in / /ip.txt /full.txt /json; do
    curl -sSI "https://test.example.com$path"
done
```

Each response should include `Cache-Control` with `no-store` and should not include an `ETag`. Send an unconditional GET to retrieve the current diagnostics: Nginx can still respond with `304 Not Modified` to `If-None-Match: *` according to HTTP semantics, even without an ETag.

### Caddy

Use a standard [Caddy](https://caddyserver.com/) build compiled with Go 1.25 or newer (check `caddy build-info`). The native [templates handler](https://caddyserver.com/docs/caddyfile/directives/templates) renders client diagnostics and accesses Go's TLS connection state without a separate application or custom plugin.

The templates are in `caddy/`. The following Caddyfile site block keeps the original URLs (`/`, `/index.shtml`, `/ip.txt`, `/full.txt`, `/json`, and `/style.css`). Change the hostname and repository path to match your deployment. Both HTTP and HTTPS are explicitly enabled so that unencrypted connections can be tested too; remove the HTTP site address if you prefer automatic HTTPS redirects.

```caddyfile
http://test.example.com, https://test.example.com {
    header {
        Cache-Control "no-store"
        X-Content-Type-Options nosniff
        Referrer-Policy no-referrer
    }

    handle /style.css {
        root * /var/www/testpage
        file_server
    }

    @diagnostics path / /index.html /index.shtml /ip.txt /full.txt /json
    handle @diagnostics {
        root * /var/www/testpage/caddy

        # Do not let static file preconditions or ranges bypass rendering.
        request_header -If-None-Match
        request_header -If-Modified-Since
        request_header -If-Match
        request_header -If-Unmodified-Since
        request_header -If-Range
        request_header -Range

        header {
            -ETag
            -Last-Modified
        }

        rewrite /index.shtml /index.html
        rewrite /json /diagnostics.json
        templates {
            mime text/html text/plain application/json
        }
        file_server
    }

    handle {
        respond 404
    }
}
```

The displayed client address honors Caddy's [trusted proxy configuration](https://caddyserver.com/docs/caddyfile/options#trusted-proxies); the connected peer is shown separately. Without trusted proxies, both refer to the direct connection. TLS details (including the negotiated key exchange, ALPN, ECH acceptance and session resumption) describe the connection **terminated at Caddy**, not a TLS connection at a preceding CDN or proxy. A hybrid group such as X25519MLKEM768 indicates hybrid post-quantum key exchange, not post-quantum authentication. ECH acceptance is a yes/no result; enabling [ECH](https://caddyserver.com/docs/automatic-https#encrypted-clienthello) and publishing its DNS configuration is separate from displaying it. Reverse DNS and cipher key length are not included. No external API or JavaScript is needed.

HTML values from request data are explicitly escaped, and the text endpoints remain plain text. The configuration restricts template processing to those diagnostic paths and prevents caching and conditional static-file responses. Disable any overriding cache policy at an upstream CDN or proxy.

### lighttpd

Use lighttpd 1.4.79 or newer with its native [mod_magnet](https://redmine.lighttpd.net/projects/lighttpd/wiki/mod_magnet) module; on Debian the module is packaged as `lighttpd-modules-lua`. For HTTPS, also enable `mod_openssl` (`lighttpd-mod-openssl` on Debian). The Lua handler runs inside lighttpd, without CGI, FastCGI, another service or external libraries.

Unlike Apache and Nginx SSI, lighttpd's `mod_ssi` through 1.4.85 does not honor output encoding attributes. Using it to echo untrusted client headers would make safe HTML and JSON rendering difficult. The embedded handler explicitly HTML-escapes displayed values and implements the same URI percent-encoding contract for JSON. No SSI processing or command execution is required.

The following is a standalone lighttpd instance example. Adjust the repository and certificate paths, and configure the service user according to your distribution. For an existing shared instance, load the modules once, scope the document root, handler, range policy and stylesheet alias to the testpage host, and keep the repository out of other document roots.

```lighttpd
server.modules = ( "mod_openssl", "mod_alias", "mod_magnet" )
server.document-root = "/var/www/testpage/lighttpd"
server.bind = "0.0.0.0"
server.port = 80
server.v4mapped = "disable"

$SERVER["socket"] == "[::]:80" {}

$SERVER["socket"] == "0.0.0.0:443" {
    ssl.engine = "enable"
    ssl.pemfile = "/path/to/fullchain.pem"
    ssl.privkey = "/path/to/privkey.pem"
}

$SERVER["socket"] == "[::]:443" {
    ssl.engine = "enable"
    ssl.pemfile = "/path/to/fullchain.pem"
    ssl.privkey = "/path/to/privkey.pem"
}

magnet.attract-raw-url-to = ( "/var/www/testpage/lighttpd/testpage.lua" )
static-file.exclude-extensions = ( ".lua", ".conf" )
server.range-requests = "disable"
mimetype.assign = ( ".css" => "text/css" )

$HTTP["url"] == "/style.css" {
    alias.url = ( "/style.css" => "/var/www/testpage/style.css" )
}
```

For HTTP-only testing, omit `mod_openssl` and both port 443 socket blocks. Validate with `lighttpd -tt -f /etc/lighttpd/lighttpd.conf` before restarting. The handler serves `/`, `/index.html`, `/index.shtml`, `/ip.txt`, `/full.txt`, `/json`, and the shared `/style.css` only. GET and HEAD are supported; other methods are rejected. Diagnostic responses use `Cache-Control: no-store`, ignore static-file validators and ranges, and never expose the local listening IP address or the Lua source. Disable any overriding CDN or proxy cache.

With `mod_openssl`, the reported TLS version, cipher and cipher key length describe the connection terminated at lighttpd (not at an upstream proxy or CDN). The tested lighttpd interface does not expose a server name indication (SNI), negotiated TLS key-exchange group, ALPN or session-resumption value to the handler, so those values are omitted from the HTML and text pages and `tls.sni_percent_encoded` is null in JSON. The HTTP version still reflects the request protocol. Reverse DNS is not performed. The client address is taken from lighttpd's request state, not directly from an arbitrary forwarding header; trusted reverse proxies require separate [mod_extforward](https://redmine.lighttpd.net/projects/lighttpd/wiki/Mod_extforward) configuration.

## JSON endpoint

All server setups above expose `/json` with `Content-Type: application/json` and link to it from the HTML page. It returns a request-scoped diagnostic object:

```json
{
  "client_ip": "192.0.2.1",
  "ip_version": 4,
  "server_port": 443,
  "http_version": "HTTP/2.0",
  "tls": {
    "enabled": true,
    "version": "TLSv1.3",
    "cipher": "TLS_AES_256_GCM_SHA384",
    "sni_percent_encoded": "test.example.com"
  },
  "request_percent_encoded": {
    "host": "test.example.com",
    "method": "GET",
    "user_agent": "Example%20Agent",
    "connection": null,
    "accept_language": "en",
    "accept": "*/*"
  }
}
```

The connection fields are reported by the web server; HTTP and TLS version names can differ between implementations. The local listening IP address is deliberately omitted from all diagnostic responses to avoid exposing internal server or container addresses. The HTML and full-text pages show the hostname and listening port instead; JSON retains `server_port` and the request host. `tls.enabled` is false for cleartext HTTP and the remaining TLS fields are null. Absent optional values are also null rather than diagnostic display strings. As on the HTML page, TLS refers to the connection terminated at the serving web server; `client_ip` uses that server's configured trusted-proxy logic.

Apache and Nginx SSI cannot JSON-escape arbitrary client-provided strings. The `request_percent_encoded` object and `tls.sni_percent_encoded` therefore explicitly contain percent-encoded strings (decode them once as URI percent escapes, **not** form encoding; literal `+` stays a plus). Caddy and HAProxy follow the same contract using their native encoding functions. This preserves arbitrary request values without interpreting quotation marks, backslashes, controls or non-ASCII bytes as JSON syntax; servers may escape different safe characters. Missing or empty values are null. No extra runtime or plugin is needed.

For example, to read the JSON:

```shell
curl -fsS https://test.example.com/json | jq .
```

## You can test it here:

https://test.bernd.network 
(IPv4 only: https://test4.bernd.network IPv6 only: https://test6.bernd.network)

https://test.matthiashille.com 
(IPv4 only: https://test4.matthiashille.com IPv6 only: https://test6.matthiashille.com)

https://test.mazdermind.de 
(IPv4 only: https://test4.mazdermind.de IPv6 only: https://test6.mazdermind.de)

https://test.dssr.ch
