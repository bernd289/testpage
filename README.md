# testpage

this is an alternative to http://test.schrimpe.de/

## Setup

### Apache

1. Enable [mod_include](https://httpd.apache.org/docs/2.4/mod/mod_include.html) (SSI). The supplied `.htaccess` enables SSI with `IncludesNOEXEC`: the page can read variables but does not need SSI command execution. Enable the usual `mod_mime` and `mod_dir` modules; `mod_headers` is used for cache-control headers when available.

2. Enable reverse DNS lookups only in the virtual host(s) serving testpage. Leave the main server's `HostnameLookups` setting at its default (`Off`) to avoid extra DNS lookups for unrelated sites.

   Add the following inside each testpage HTTP or HTTPS virtual host, adjusting the directory to match your document root:

   ```apache
   HostnameLookups On

   <Directory "/var/www/testpage">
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

1. Check that your Nginx has the [http_sub_module](https://nginx.org/en/docs/http/ngx_http_sub_module.html) enabled:

```shell
nginx -V | grep -q http_sub_module && echo "http_sub_module enabled" || echo "http_sub_module disabled"
```

2. Configure an nginx site with the replacements:

```
geo $ipversion {
        ::0/0 ipv6;
        0.0.0.0/0 ipv4;
}

server {
    server_name .test.example.com;

    listen 80;
    listen [::]:80;
    listen 443 ssl http2;
    listen [::]:443 ssl http2;
    root /var/www/testpage;
    index index.shtml;

    location / {
        sub_filter '<!--#echo var="DATE_LOCAL" -->' '$date_local';
        sub_filter '<!--#echo var="DATE_GMT" -->' '$date_gmt';
        sub_filter '<!--#echo var="HTTP_ACCEPT_LANGUAGE" -->' '$http_accept_language';
        sub_filter '<!--#echo var="HTTP_ACCEPT" -->' '$http_accept';
        sub_filter '<!--#echo var="HTTP_CONNECTION" -->' '$http_connection';
        sub_filter '<!--#echo var="HTTP_IPVERSION" -->' '$ipversion';
        sub_filter '<!--#echo var="HTTP_USER_AGENT" -->' '$http_user_agent';
        sub_filter '<!--#echo var="HTTPS" -->' '$https';
        sub_filter '<!--#echo var="REMOTE_ADDR" -->' '$remote_addr';
        sub_filter '<!--#echo var="REMOTE_HOST" -->' '';
        sub_filter '<!--#echo var="REMOTE_PORT" -->' '$remote_port';
        sub_filter '<!--#echo var="REQUEST_METHOD" -->' '$request_method';
        sub_filter '<!--#echo var="SERVER_NAME" -->' '$host';
        sub_filter '<!--#echo var="SERVER_ADDR" -->' '$server_addr';
        sub_filter '<!--#echo var="SERVER_PORT" -->' '$server_port';
        sub_filter '<!--#echo var="SERVER_PROTOCOL" -->' '$server_protocol';
        sub_filter '<!--#echo var="SSL_PROTOCOL" -->' '$ssl_protocol';
        sub_filter '<!--#echo var="SSL_CIPHER" -->' '$ssl_cipher';
        sub_filter '<!--#echo var="SSL_TLS_SNI" -->' '$ssl_server_name';
        sub_filter_once off;
    }
}
```


## You can test it here:

https://test.matthiashille.com 
(IPv4 only: https://test4.matthiashille.com IPv6 only: https://test6.matthiashille.com)

https://test.mazdermind.de 
(IPv4 only: https://test4.mazdermind.de IPv6 only: https://test6.mazdermind.de)

https://test.dssr.ch

## Disable caching (Nginx)

Diagnostic responses contain request-specific data such as the client's IP address. Add the following directives inside the testpage `server` block (not globally in the `http` block). This applies to the HTML page and the `ip.txt` and `full.txt` endpoints.

```nginx
expires off;
etag off;
if_modified_since off;
add_header Cache-Control "no-store, no-cache, max-age=0, must-revalidate" always;
add_header Pragma "no-cache" always;
add_header Expires "Thu, 01 Jan 1970 00:00:00 GMT" always;
```

The `no-store` directive instructs browsers and shared caches not to store these responses. The other directives retain compatibility with older clients and prevent inherited expiry settings or static-file validators from interfering with the diagnostic output. If you also configure `add_header` in a nested location, ensure the cache headers are still inherited or repeat them there; retain any required security headers defined at a higher level. Disable caching for this site at any reverse proxy or CDN that overrides the origin's cache policy.

After validating your configuration with `nginx -t` and reloading Nginx, check the response headers (substitute your own hostname):

```shell
for path in / /ip.txt /full.txt; do
    curl -sSI "https://test.example.com$path"
done
```

Each response should include `Cache-Control` with `no-store` and should not include an `ETag`.
