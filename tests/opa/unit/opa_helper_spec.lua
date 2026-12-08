describe("OPA input helper", function()
	local helper, state, saved, old_ngx
	local modules = { "apisix.core", "apisix.http.service", "opa.helper" }

	local function copy(value)
		if type(value) ~= "table" then return value end
		local result = {}
		for key, item in pairs(value) do result[key] = copy(item) end
		return result
	end

	before_each(function()
		saved, old_ngx = {}, _G.ngx
		for _, name in ipairs(modules) do
			saved[name] = { loaded = package.loaded[name], preload = package.preload[name] }
			package.loaded[name] = nil
		end
		state = { body = '{"id":1}', decoded = { id = 1 }, errors = {} }
		_G.ngx = { time = function() return 123 end }
		package.preload["apisix.core"] = function()
			return {
				request = {
					get_scheme = function() return "https" end, get_method = function() return "POST" end,
					get_host = function() return "example.test" end, get_port = function() return 443 end,
					headers = function() return { Authorization = "Bearer token" } end,
					get_uri_args = function() return { q = "value" } end,
					get_body = function() return state.body, state.body_err end,
				},
				json = { decode = function() return state.decoded, state.decode_err end },
				table = { deepcopy = copy, clone = copy },
				log = { error = function(err) table.insert(state.errors, err) end },
			}
		end
		package.preload["apisix.http.service"] = function()
			return { get = function(id) state.service_id = id; return state.service end }
		end
		helper = require("opa.helper")
	end)

	after_each(function()
		for _, name in ipairs(modules) do
			package.loaded[name], package.preload[name] = saved[name].loaded, saved[name].preload
		end
		_G.ngx = old_ngx
	end)

	it("builds request and optional context without upstream details or mutating originals", function()
		state.service = { value = { id = "service", upstream = { nodes = {} } } }
		local ctx = {
			var = { uri = "/resource", server_addr = "127.0.0.1", server_port = 443, remote_addr = "10.0.0.1", remote_port = 1234 },
			matched_route = { value = { id = "route", upstream = { nodes = {} } } },
			service_id = "service", consumer = { username = "alice" },
		}
		local result = helper.build_opa_input({ with_body = true, with_route = true, with_service = true,
			with_consumer = true }, ctx, "http")
		assert.same({
			type = "http",
			request = { scheme = "https", method = "POST", host = "example.test", port = 443, path = "/resource",
				headers = { Authorization = "Bearer token" }, query = { q = "value" }, body = { id = 1 } },
			var = { server_addr = "127.0.0.1", server_port = 443, remote_addr = "10.0.0.1", remote_port = 1234, timestamp = 123 },
			route = { id = "route" }, service = { id = "service" }, consumer = { username = "alice" },
		}, result.input)
		assert.equals("service", state.service_id)
		assert.is_not_nil(ctx.matched_route.value.upstream)
		assert.is_not_nil(state.service.value.upstream)
	end)

	it("uses raw body for non-JSON and omits body on read error", function()
		local ctx = { var = { uri = "/" } }
		state.body, state.decoded, state.decode_err = "plain text", nil, "not JSON"
		local result = helper.build_opa_input({ with_body = true }, ctx, "http")
		assert.equals("plain text", result.input.request.body)
		state.body, state.body_err = nil, "body unavailable"
		result = helper.build_opa_input({ with_body = true }, ctx, "http")
		assert.is_nil(result.input.request.body)
		assert.same({ "failed to get request body: body unavailable" }, state.errors)
	end)
end)
