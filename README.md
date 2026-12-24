# testpage

this is an alternative to http://test.schrimpe.de/

## Setup

### Apache

1. Activate SSI in Apache: https://httpd.apache.org/docs/current/mod/mod_include.html


2. Activate Hostname Lookup in Apache.

Therefore change the following line from "Off" to "On" in the main apache2 conf, e.g. on Ubuntu

Original:
`HostnameLookups Off`

Change to:
`HostnameLookups On`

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

    add_header X-Content-Type-Options nosniff always;

    location / {
        ssi on;
        ssi_types text/plain;
    }

    location = /style.css {
        alias /var/www/testpage/style.css;
    }
}
```

The example uses `http2 on` (Nginx 1.25.1+ with the HTTP/2 module). On older Nginx versions, use the `http2` parameter on the TLS `listen` directives instead, or omit HTTP/2 if the module is unavailable.

SSI automatically processes HTML; `ssi_types text/plain` also enables it for both text endpoints. HTML values are entity-encoded, including request headers, while the text endpoints return plain text without HTML encoding. The Nginx templates omit TLS cipher key length and indicate that reverse DNS is unavailable because Nginx does not provide equivalent built-in variables for these fields.

## You can test it here:

https://test.matthiashille.com 
(IPv4 only: https://test4.matthiashille.com IPv6 only: https://test6.matthiashille.com)

https://test.mazdermind.de 
(IPv4 only: https://test4.mazdermind.de IPv6 only: https://test6.mazdermind.de)

https://test.dssr.ch
