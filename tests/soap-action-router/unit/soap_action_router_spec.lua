describe("soap-action-router", function()
	local plugin, headers, added, body, body_err, parse_error, parsed_root
	local saved, old_ngx
	local modules = { "apisix.core", "xml2lua", "xmlhandler.tree", "ngx", "apisix.plugins.soap-action-router" }

	before_each(function()
		saved, old_ngx = {}, _G.ngx
		for _, name in ipairs(modules) do
			saved[name] = { loaded = package.loaded[name], preload = package.preload[name] }
			package.loaded[name] = nil
		end
		headers, added, body, body_err, parse_error, parsed_root = {}, {}, nil, nil, nil, {}
		_G.ngx = { req = { get_headers = function() return headers end } }
		package.preload.ngx = function() return _G.ngx end
		package.preload["apisix.core"] = function()
			return {
				log = { info = function() end, warn = function() end, error = function() end },
				request = {
					add_header = function(name, value) added[name] = value end,
					get_body = function() return body, body_err end,
				},
			}
		end
		package.preload["xmlhandler.tree"] = function()
			return { new = function() return { root = parsed_root } end }
		end
		package.preload.xml2lua = function()
			return { parser = function()
				return { parse = function()
					if parse_error then error(parse_error) end
				end }
			end }
		end
		plugin = require("apisix.plugins.soap-action-router")
	end)

	after_each(function()
		for _, name in ipairs(modules) do
			package.loaded[name], package.preload[name] = saved[name].loaded, saved[name].preload
		end
		_G.ngx = old_ngx
	end)

	it("accepts a quoted SOAPAction without adding a header", function()
		headers.SOAPAction = "  \"urn:lookup\"  "
		assert.is_nil(plugin.access({ match_action = "urn:lookup" }))
		assert.same({}, added)
	end)

	it("rejects a mismatched SOAPAction even when another source matches", function()
		headers.SOAPAction = "urn:wrong"
		headers["Content-Type"] = 'application/soap+xml;action="urn:lookup"'
		body, parsed_root = "<xml/>", { Action = "urn:lookup" }
		local status, response = plugin.access({ match_action = "urn:lookup" })
		assert.equals(403, status)
		assert.same({ message = "Forbidden: Invalid or missing SOAPAction." }, response)
		assert.same({}, added)
	end)

	it("extracts a SOAP 1.2 content-type action into a header", function()
		headers["Content-Type"] = 'application/soap+xml;action="urn:lookup"'
		assert.is_nil(plugin.access({ match_action = "urn:lookup" }))
		assert.equals("urn:lookup", added.SOAPAction)
	end)

	it("finds a matching namespaced action in a nested body", function()
		body = "<envelope/>"
		parsed_root = { Envelope = { Header = { ["wsa:Action"] = "urn:lookup" } } }
		assert.is_nil(plugin.access({ match_action = "urn:lookup" }))
		assert.equals("urn:lookup", added.SOAPAction)
	end)

	it("rejects unreadable or malformed request bodies", function()
		body_err = "unavailable"
		assert.equals(403, plugin.access({ match_action = "urn:lookup" }))
		body, body_err, parse_error = "<bad", nil, "invalid XML"
		assert.equals(403, plugin.access({ match_action = "urn:lookup" }))
		assert.same({}, added)
	end)
end)
