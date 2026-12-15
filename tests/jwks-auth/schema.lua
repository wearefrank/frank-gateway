local jsonschema = require("jsonschema")

package.loaded["apisix.core"] = {
    schema = {
        check = function(schema, conf)
            return jsonschema.generate_validator(schema)(conf)
        end,
    },
}

local plugin = require("apisix.plugins.jwks-auth")

local function check(conf, expected)
    local ok, err = plugin.check_schema(conf)
    assert(ok == expected, "unexpected validation result: " .. tostring(err))
end

local client = {
    mode = "client",
    token_endpoint = "https://idp.example/token",
    client_id = "client",
    private_key = "private",
    kid = "key",
}
check(client, true)
assert(client.use_cache == true and client.timeout == 5000)

local publisher = {
    mode = "publisher",
    keys = {{kid = "key", public_key = "public"}},
}
check(publisher, true)
assert(publisher.use_cache == nil and publisher.timeout == nil and publisher.private_key == nil)

check({mode = "publisher", keys = {{kid = "key", public_key = "public"}}, private_key = "private"}, false)
check({mode = "publisher", keys = {{kid = "key", public_key = "public"},
    {kid = "key", public_key = "public"}}}, false)
check({mode = "client", token_endpoint = "https://idp.example/token",
    client_id = "client", private_key = "private"}, false)
check({mode = "client", token_endpoint = "https://idp.example/token", client_id = "client",
    private_key = "private", kid = "key", keys = {{kid = "key", public_key = "public"}}}, false)
check({mode = "unknown"}, false)
check({}, false)

print("jwks-auth schema validation passed")
