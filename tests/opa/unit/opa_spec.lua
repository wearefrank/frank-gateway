describe("OPA decision plugin", function()
	local plugin, state, saved
	local modules = { "apisix.core", "resty.http", "apisix.plugins.opa.helper", "opa" }

	before_each(function()
		saved = {}
		for _, name in ipairs(modules) do
			saved[name] = { loaded = package.loaded[name], preload = package.preload[name] }
			package.loaded[name] = nil
		end
		state = { response = { body = "response" }, upstream = {} }
		package.preload["apisix.core"] = function()
			return {
				log = { error = function() end },
				json = {
					encode = function(value) return value end,
					decode = function() return state.decoded, state.decode_err end,
				},
				request = { set_header = function(ctx, name, value) state.upstream[name] = value; state.ctx = ctx end },
				response = { set_header = function(headers) state.response_headers = headers end },
			}
		end
		package.preload["apisix.plugins.opa.helper"] = function()
			return { build_opa_input = function(conf, ctx, subsystem)
				state.input_args = { conf, ctx, subsystem }
				return { input = "built" }
			end }
		end
		package.preload["resty.http"] = function()
			return { new = function()
				return {
					set_timeout = function(_, timeout) state.timeout = timeout end,
					request_uri = function(_, endpoint, params)
						state.endpoint, state.params = endpoint, params
						return state.response, state.error
					end,
				}
			end }
		end
		plugin = require("opa")
	end)

	after_each(function()
		for _, name in ipairs(modules) do
			package.loaded[name], package.preload[name] = saved[name].loaded, saved[name].preload
		end
	end)

	it("posts input and forwards only explicitly allowed decision headers", function()
		local conf = { host = "https://opa", policy = "authz/allow", timeout = 1000, ssl_verify = true,
			keepalive = true, keepalive_timeout = 5000, keepalive_pool = 3,
			send_headers_upstream = { "X-Role", "X-Missing" } }
		local ctx = {}
		state.decoded = { result = { allow = true, headers = { ["X-Role"] = "admin", ["X-Secret"] = "no" } } }
		assert.is_nil(plugin.access(conf, ctx))
		assert.same({ conf, ctx, "http" }, state.input_args)
		assert.equals("https://opa/v1/data/authz/allow", state.endpoint)
		assert.equals(1000, state.timeout)
		assert.same({ method = "POST", body = { input = "built" }, headers = { ["Content-Type"] = "application/json" },
			keepalive = true, ssl_verify = true, keepalive_timeout = 5000, keepalive_pool = 3 }, state.params)
		assert.same({ ["X-Role"] = "admin" }, state.upstream)
		assert.equals(ctx, state.ctx)
	end)

	it("denies with policy status, reason and response headers", function()
		state.decoded = { result = { allow = false, status_code = 429, reason = "quota",
			headers = { ["Retry-After"] = "60" } } }
		local status, reason = plugin.access({ host = "http://opa", policy = "authz" }, {})
		assert.equals(429, status)
		assert.equals("quota", reason)
		assert.same({ ["Retry-After"] = "60" }, state.response_headers)
		assert.same({}, state.upstream)
	end)

	it("fails closed on unavailable and malformed decisions", function()
		local conf = { host = "http://opa", policy = "authz" }
		state.response, state.error = nil, "unreachable"
		assert.equals(403, plugin.access(conf, {}))
		state.response, state.decoded, state.decode_err = { body = "bad" }, nil, "invalid JSON"
		assert.equals(503, plugin.access(conf, {}))
		state.decoded, state.decode_err = {}, nil
		assert.equals(503, plugin.access(conf, {}))
	end)
end)
