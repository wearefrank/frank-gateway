describe("token-client-common", function()
	local common, plugin, saved, old_ngx, state
	local modules = { "apisix.core", "net.url", "resty.http", "apisix.plugins.token-client-common" }

	before_each(function()
		saved, old_ngx = {}, _G.ngx
		for _, name in ipairs(modules) do
			saved[name] = { loaded = package.loaded[name], preload = package.preload[name] }
			package.loaded[name] = nil
		end
		state = { cache = {}, headers = {}, status = 200, response = "token-response" }
		_G.ngx = {
			shared = { ["test-client-cache"] = {
				get = function(_, key) return state.cache[key] end,
				set = function(_, key, value, ttl)
					state.cache[key], state.ttl = value, ttl
				end,
			} },
			escape_uri = function(value) return tostring(value):gsub(" ", "%%20") end,
		}
		package.preload["apisix.core"] = function()
			return {
				log = { info = function() end, error = function() end },
				schema = { TYPE_METADATA = "metadata", check = function() return true end },
				request = { add_header = function(ctx, name, value) state.headers[name] = value; state.ctx = ctx end },
				json = { decode = function() return state.decoded end },
			}
		end
		package.preload["net.url"] = function()
			return { parse = function()
				state.parsed = true
				return { scheme = "https", host = "idp.example", port = 443, path = "/token" }
			end }
		end
		package.preload["resty.http"] = function()
			return { new = function()
				return {
					connect = function(_, opts) state.connect = opts; return not state.connect_err, state.connect_err end,
					request = function(_, opts)
						state.request = opts
						return { status = state.status, read_body = function() return state.response end }, state.call_err
					end,
					close = function() state.closed = true end,
				}
			end }
		end
		common = require("apisix.plugins.token-client-common")
		plugin = common.new({
			name = "test-client", schema = {}, set_ssl_server_name = true,
			get_cache_key = function(conf) return conf.client end,
			build_request = function() return "grant_type=client_credentials", "application/x-www-form-urlencoded" end,
		})
	end)

	after_each(function()
		for _, name in ipairs(modules) do
			package.loaded[name], package.preload[name] = saved[name].loaded, saved[name].preload
		end
		_G.ngx = old_ngx
	end)

	it("encodes ordered form fields and custom values", function()
		local body, content_type = common.encode_form({ { "client", "a b" }, { "grant", "client" } }, { extra = "x y" })
		assert.equals("client=a%20b&grant=client&extra=x%20y", body)
		assert.equals("application/x-www-form-urlencoded", content_type)
	end)

	it("uses an enabled cached token without contacting the IDP", function()
		state.cache.client = "cached"
		local ctx = {}
		plugin.access({ client = "client", use_cache = true }, ctx)
		assert.equals("Bearer cached", state.headers.Authorization)
		assert.equals(ctx, state.ctx)
		assert.is_nil(state.parsed)
	end)

	it("refreshes when caching is disabled and stores the token with the fallback TTL", function()
		state.cache.client = "old"
		state.decoded = { access_token = "new" }
		local conf = { client = "client", token_endpoint = "https://idp.example/token", ssl_verify = true,
			use_cache = false, default_expiration = 300 }
		assert.is_nil(plugin.access(conf, {}))
		assert.same({ host = "idp.example", port = 443, scheme = "https", ssl_verify = true,
			ssl_server_name = "idp.example" }, state.connect)
		assert.same({ path = "/token", body = "grant_type=client_credentials", method = "POST",
			headers = { ["Content-Type"] = "application/x-www-form-urlencoded" } }, state.request)
		assert.equals("new", state.cache.client)
		assert.equals(300, state.ttl)
		assert.equals("Bearer new", state.headers.Authorization)
		assert.is_true(state.closed)
	end)

	it("uses the IDP expiration when supplied", function()
		state.decoded = { access_token = "new", expires_in = 42 }
		plugin.access({ client = "client", token_endpoint = "https://idp.example/token", default_expiration = 300 }, {})
		assert.equals(42, state.ttl)
	end)

	it("closes failed connections and propagates the connection error", function()
		state.connect_err = "connection refused"
		local status, response = plugin.access({ client = "client", token_endpoint = "https://idp.example/token" }, {})
		assert.equals(500, status)
		assert.same({ message = "connection refused" }, response)
		assert.is_true(state.closed)
		assert.is_nil(state.request)
	end)

	it("propagates IDP rejection without adding authorization or caching", function()
		state.status, state.response = 401, "bad credentials"
		local status, response = plugin.access({ client = "client", token_endpoint = "https://idp.example/token" }, {})
		assert.equals(401, status)
		assert.same({ message = "bad credentials" }, response)
		assert.is_true(state.closed)
		assert.is_nil(state.cache.client)
		assert.is_nil(state.headers.Authorization)
	end)
end)
