describe("jwks-auth schema", function()
	local plugin
	local loaded, preload
	local modules = {
		"apisix.core",
		"resty.http",
		"resty.openssl.pkey",
		"resty.openssl.rand",
		"resty.sha256",
		"ngx.base64",
		"apisix.plugins.jwks-auth",
	}
	local validator_modules = { "jsonschema", "jsonschema.store", "net.url", "cjson.safe" }

	before_each(function()
		loaded, preload = {}, {}
		for _, name in ipairs(modules) do
			loaded[name], preload[name] = package.loaded[name], package.preload[name]
			package.loaded[name] = nil
			if name ~= "apisix.plugins.jwks-auth" then
				package.preload[name] = function()
					return {}
				end
			else
				package.preload[name] = nil
			end
		end
		for _, name in ipairs(validator_modules) do
			loaded[name], preload[name] = package.loaded[name], package.preload[name]
			package.loaded[name], package.preload[name] = nil, nil
		end
		local ngx = _G.ngx
		_G.ngx = nil
		local ok, jsonschema = pcall(require, "jsonschema")
		_G.ngx = ngx
		assert.is_true(ok, tostring(jsonschema))
		package.loaded["apisix.core"] = {
			schema = {
				check = function(schema, conf)
					return jsonschema.generate_validator(schema)(conf)
				end,
			},
		}
		plugin = require("apisix.plugins.jwks-auth")
	end)

	after_each(function()
		for _, name in ipairs(modules) do
			package.loaded[name], package.preload[name] = loaded[name], preload[name]
		end
		for _, name in ipairs(validator_modules) do
			package.loaded[name], package.preload[name] = loaded[name], preload[name]
		end
	end)

	it("accepts a client configuration and applies client defaults", function()
		local conf = {
			mode = "client",
			token_endpoint = "https://idp.example/token",
			client_id = "client",
			private_key = "private",
			kid = "key",
		}
		assert.is_true(plugin.check_schema(conf))
		assert.is_true(conf.use_cache)
		assert.equal(5000, conf.timeout)
	end)

	it("accepts a publisher configuration without client defaults", function()
		local conf = { mode = "publisher", keys = { { kid = "key", public_key = "public" } } }
		assert.is_true(plugin.check_schema(conf))
		assert.is_nil(conf.use_cache)
		assert.is_nil(conf.timeout)
		assert.is_nil(conf.private_key)
	end)

	it("rejects fields from another mode", function()
		assert.is_false(plugin.check_schema({
			mode = "publisher",
			keys = { { kid = "key", public_key = "public" } },
			private_key = "private",
		}))
		assert.is_false(plugin.check_schema({
			mode = "client",
			token_endpoint = "https://idp.example/token",
			client_id = "client",
			private_key = "private",
			kid = "key",
			keys = { { kid = "key", public_key = "public" } },
		}))
	end)

	it("rejects duplicate publisher key IDs", function()
		assert.is_false(plugin.check_schema({
			mode = "publisher",
			keys = { { kid = "key", public_key = "public" }, { kid = "key", public_key = "public" } },
		}))
	end)

	it("rejects missing client fields and invalid or missing modes", function()
		assert.is_false(plugin.check_schema({
			mode = "client",
			token_endpoint = "https://idp.example/token",
			client_id = "client",
			private_key = "private",
		}))
		assert.is_false(plugin.check_schema({ mode = "unknown" }))
		assert.is_false(plugin.check_schema({}))
	end)
end)
