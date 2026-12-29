# Frank-sender Plugin

## Description:

The `frank-sender` transforms a request or an upstream response through a configured Frank endpoint.

By default (`phase: pre-upstream`), it replaces the incoming request body with Frank's response before forwarding the request upstream. With `phase: post-upstream`, it sends the upstream response body to Frank and returns Frank's transformed body to the client.

[!WARNING] 
Post upstream processing overrides default upstream behavior, it has a similair functionality, but should be treated as experimental. 

## Features:
- Request payload transformation before the actual upstream receives the request.
- Upstream response payload transformation.
- Centralized translation/mapping logic in an external Frank service.
- Reusing the same transformation behavior across multiple routes.

## Requirements:

## Behavior

With `phase: pre-upstream`, the plugin runs in `access`:

1. Reads the incoming request body.
2. Passes the complete `frank_endpoint` URL to the HTTP client.
3. Builds an HTTP request to Frank using:
   - The incoming HTTP method.
   - Incoming request headers.
   - Incoming request body (if present).
   - Query string from `frank_endpoint` (if present).
4. Calls Frank via `resty.http:request_uri`, which handles URL parsing and reads the complete response.
5. Reads Frank's response body.
6. Replaces the Gateway in-flight request body with Frank's response body.
7. Continues normal routing to the configured upstream.

With `phase: post-upstream`, the plugin runs in `before_proxy`, which still permits network I/O:

1. Uses APISIX's selected upstream node, rewritten URI, upstream Host, and route/upstream timeouts to fetch the upstream response.
2. Sends the complete upstream response body to Frank, using the incoming HTTP method and request headers, but the upstream response's Content-Type.
3. Returns Frank's body with the upstream status and response headers. Content-Type and Content-Encoding come from Frank, Content-Length is recalculated, and stale validators and range headers are removed.

HEAD requests and upstream 204/205/304 responses bypass Frank and retain their bodyless response semantics. Range headers are not forwarded upstream, since transformation requires a complete representation; unexpected partial (206) responses are rejected.

Both modes log failures and return 502 if an HTTP call, body read, or Frank transformation fails. Frank must return status 200.

For HTTPS Frank endpoints, the gateway verifies the certificate and hostname. By default it uses the gateway's trusted certificates; `ca_certs` replaces that trust store for the Frank connection only. Untrusted or invalid certificates cause a 502 response. Disabling verification with `ssl_verify: false` is insecure and should be limited to development.

When `api_key` is configured, the Frank request uses it as the `X-API-Key` header, replacing any incoming value for that request only. When omitted, incoming headers are forwarded as before.

Network calls cannot run in `body_filter`: OpenResty disables both request-body reads and cosocket I/O there. Changing `ngx.arg[1]` alone cannot perform an external Frank transformation.

## Known issues: 

- Response headers from Frank are not copied to the in-flight request.
- Query parameters from the original request URL are not explicitly forwarded unless present in copied headers or body.
- Post-upstream mode buffers complete bodies in memory; it is not suitable for streaming or unbounded responses.
- Post-upstream mode supports HTTP/HTTPS upstreams, not gRPC or protocol upgrades. It uses a Lua HTTP client instead of NGINX proxying, so NGINX upstream retries, passive health reporting, caching, and upstream timing variables are not available.
- Post-upstream mode supports upstream TLS verification and client certificates, but not per-upstream `tls.ca_certs`; verified HTTPS uses the gateway's configured trusted certificates.
- Post-upstream mode requests an uncompressed upstream response and returns 502 if the upstream nevertheless sends an encoded body.


## Configuration

### Plugin Metadata 
| Name | Type | Priority |
| --- | --- | --- |
| `frank-sender` | `default` | `1` |

### Plugin Schema

The plugin has one required field and four optional fields:

| Name | Type | Required | Description |
|------|------|----------|-------------|
| frank_endpoint | string | Yes | Full URL of the Frank service endpoint that receives the request copy and returns the transformed body |
| phase | string | No | `pre-upstream` (default) transforms the request; `post-upstream` transforms the upstream response |
| api_key | string | No | Nonempty API key sent to Frank in the `X-API-Key` header |
| ssl_verify | boolean | No | Verify Frank's TLS certificate and hostname; defaults to `true` |
| ca_certs | array of strings | No | One PEM-encoded CA certificate per entry, trusted for the HTTPS Frank connection instead of the gateway trust store; requires `ssl_verify` |

Protect the API key in configuration and use an HTTPS Frank endpoint to protect it in transit.

### Configuration Example 

```yaml
routes:
  - name: frank-test
    id: 3
    uri: /frank-sender
    upstream_id: 1
    plugins:
      proxy-rewrite:
        uri: /any
      frank-sender:
        phase: pre-upstream
        frank_endpoint: http://host.docker.internal:8080/api/frank-test
```

For response transformation, set `phase: post-upstream` on the same route. No `body_filter` configuration is needed.

For a private CA, configure its PEM certificate for Frank:

```yaml
frank-sender:
  frank_endpoint: https://frank.example.com/api/transform
  ssl_verify: true
  ca_certs:
    - ${{FRANK_CA_CERT}}
```

The gateway runtime must support per-socket trusted stores. If it does not, requests using `ca_certs` fail with 502 rather than falling back to the global store.
