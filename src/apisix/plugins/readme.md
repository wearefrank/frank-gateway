For developing custom plugins, follow these guidelines.
# Integration Testing

## 1. Create a test environment

Create a single dedicated test environment that can be used for:

- Automated testing pipelines
- Local development

To do this, create a folder under `tests` using the plugin name. Include a `docker-compose.yaml` and the relevant configuration files.

## 2. Add a Bruno collection

Add a Bruno collection under `tests/bruno`.

Each plugin must have its own collection file so it can be detected by the test setup.

Example collection file(this is all you need for most plugins):

```json
{
  "version": 1,
  "name": "plugin-name",
  "type": "collection"
}
```

## 3. Add Bruno environment files

Define both `docker.bru` and `local.bru`.

`docker.bru`:

```text
vars {
  baseUrl: http://host.docker.internal:9080
}
```

`local.bru`:

```text
vars {
  baseUrl: http://127.0.0.1.nip.io:9080
}
```

## 4. Add requests and tests

Add relevant requests and tests to the Bruno collection.

You do not need to cover every edge case, but include at least:

- A happy scenario
- A failure scenario

For example, for an auth plugin:

- No token -> returns `403`
- Unauthorized token -> returns `403`
- Valid token -> returns `200`

# Unit Testing

### 1. Shared test-runner Dockerfile

A single `tests/unit/Dockerfile` installs Lua 5.1, LuaRocks and Busted. It is shared across all plugin test suites.

```dockerfile
FROM alpine:3.20

RUN apk add --no-cache \
    lua5.1 \
    lua5.1-dev \
    luajit \
    luarocks \
    gcc \
    musl-dev \
    pcre-dev \
    make

RUN luarocks-5.1 install busted && \
    luarocks-5.1 install jsonschema 0.9.13-0

WORKDIR /frank-gateway

CMD ["busted", "tests"]
```

### 2. Add the `lua-unit-test` service to the plugin's `docker-compose.yaml`

Each plugin can have a compose file under `tests/<plugin-name>/docker-compose.yaml`. Add the following service to it. The `context` is the repository root so the shared Dockerfile and `.busted` configuration can be resolved.

```yaml
lua-unit-test:
  profiles: [test]
  build:
    context: ../../
    dockerfile: tests/unit/Dockerfile
  volumes:
    - ../../:/frank-gateway
  working_dir: /frank-gateway
  command: ["busted", "tests/<plugin-name>/unit"]
  networks:
    apisix:
```

### 3. Spec file location and naming

Place unit tests under the module's `unit` directory and Test::Nginx tests under `integration`. Busted discovers files automatically by the `_spec.lua` suffix.

```
tests/
  my-plugin/
    unit/
      my_plugin_spec.lua
    integration/
      my-plugin.t
  unit/
    Dockerfile
    docker-compose.yaml
  integration/
    Dockerfile
    docker-compose.yaml
    apisix.yaml
    lib/
src/
  apisix/plugins/
    my-plugin.lua
```

### 4. Mock dependencies in `before_each`

Plugins `require` APISIX runtime modules (`apisix.core`, `resty.http`, etc.) that are not available outside of NGINX. Stub them before requiring the plugin:

```lua
before_each(function()
    -- 1. Clear cached modules so tests are isolated from each other
    package.loaded["apisix.core"] = nil
    package.loaded["apisix.plugins.my-plugin"] = nil
    -- ... clear any other modules the plugin requires

    -- 2. Register lightweight fakes
    package.preload["apisix.core"] = function()
        return {
            schema = { check = function(...) return true end },
            log    = { info = function() end, error = function() end },
            -- add whatever the plugin calls
        }
    end

    -- 3. Stub _G.ngx if the plugin reads ngx.var / ngx.req
    --    If the plugin does `local ngx = require("ngx")`, register a preload instead:
    package.preload["ngx"] = function()
        return { req = { get_headers = function() return {} end } }
    end

    -- 4. Require the plugin last, after all stubs are registered
    plugin = require("apisix.plugins.my-plugin")
end)
```

### 5. Write the unit tests

Test each meaningful branch of the plugin:

```lua
it("returns 401 when no credential is present", function()
    local status, body = plugin.access({}, {})
    assert.are.same(401, status)
end)
```

### 6. Run the tests

From the repository root:

```bash
docker compose -f tests/<your-plugin>/docker-compose.yaml --profile test run --build --rm lua-unit-test
```

The per-module service runs only that module's unit tests. Run all unit suites with:

```sh
docker compose -f tests/unit/docker-compose.yaml run --build --rm unit
```

Run a module's Test::Nginx suite (including gateway stdout assertions) with:

```sh
docker compose -p fg-integration-stdout-logger -f tests/stdout-logger/docker-compose.yaml --profile test up --build --abort-on-container-exit --exit-code-from integration-test integration-test
docker compose -p fg-integration-stdout-logger -f tests/stdout-logger/docker-compose.yaml --profile test down --volumes --remove-orphans
```

Replace `stdout-logger` in the Compose paths and project name with the module to test. Target `lua-unit-test` or `integration-test` explicitly when using the `test` profile. The `bruno` profile starts the manual API test stack. Test::Nginx cases use `use Gateway;` for the shared proxy configuration, or `GatewayLogs` for stdout assertions. Each suite uses its module's APISIX YAML and Compose dependencies in an isolated project. Bruno/example assets stay in their existing locations.