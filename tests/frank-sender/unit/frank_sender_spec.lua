describe("frank-sender plugin", function()
	local plugin
	local schema_check_args
	local info_logs
	local error_logs
	local httpc_request_args
	local httpc_config
	local read_body_called
	local get_body_data_return
	local get_headers_return
	local get_method_return
	local set_body_data_calls
	local http_calls
	local response_configs
	local exit_response
	local get_body_err
	local original_ssl_module
	local original_x509_module
	local original_store_module
	local original_x509_preload
	local original_store_preload

	before_each(function()
		original_ssl_module = package.loaded["apisix.ssl"]
		original_x509_module = package.loaded["resty.openssl.x509"]
		original_store_module = package.loaded["resty.openssl.x509.store"]
		original_x509_preload = package.preload["resty.openssl.x509"]
		original_store_preload = package.preload["resty.openssl.x509.store"]
		package.loaded["apisix.core"] = nil
		package.loaded["resty.http"] = nil
		package.loaded["apisix.plugins.frank-sender"] = nil
		package.loaded["resty.openssl.x509"] = nil
		package.loaded["resty.openssl.x509.store"] = nil

		schema_check_args = nil
		info_logs = {}
		error_logs = {}
		httpc_request_args = nil
		read_body_called = false
		get_body_data_return = nil
		get_headers_return = { ["Content-Type"] = "text/xml" }
		get_method_return = "POST"
		set_body_data_calls = {}
		http_calls = {}
		response_configs = {}
		exit_response = nil
		get_body_err = nil

		httpc_config = {
			connect_err = nil,
			response_status = 200,
			response_reason = "OK",
			response_body = "<result>ok</result>",
			response_headers = { ["Content-Type"] = "text/xml" },
			response_body_err = nil,
			request_err = nil,
		}

		package.preload["resty.openssl.x509"] = function()
			return {
				new = function(pem)
					if pem == "invalid" then
						return nil, "invalid PEM"
					end
					return { pem = pem }
				end,
			}
		end
		package.preload["resty.openssl.x509.store"] = function()
			return {
				new = function()
					return {
						ctx = {},
						add = function(self, cert)
							table.insert(self.ctx, cert.pem)
							return true
						end,
					}
				end,
			}
		end

		package.preload["apisix.core"] = function()
			return {
				schema = {
					TYPE_METADATA = "metadata",
					check = function(schema, conf)
						schema_check_args = { schema = schema, conf = conf }
						return true
					end,
				},
				log = {
					info = function(...)
						table.insert(info_logs, { ... })
					end,
					error = function(...)
						table.insert(error_logs, { ... })
					end,
				},
				request = {
					get_body = function()
						read_body_called = true
						return get_body_data_return, get_body_err
					end,
					get_method = function()
						return get_method_return
					end,
				},
				response = {
					exit = function(status, body)
						exit_response = { status = status, body = body }
					end,
				},
				json = {
					encode = function(value)
						return "encoded"
					end,
				},
			}
		end

		local function make_httpc()
			local call = {}
			table.insert(http_calls, call)
			local config = response_configs[#http_calls] or httpc_config
			local client = {
				sock = {
					settrustedstore = function(self, store)
						if config.store_err then
							return nil, config.store_err
						end
						call.ca_store = store
						return true
					end,
				},
				set_timeouts = function(self, connect, send, read)
					call.timeouts = { connect, send, read }
				end,
				request_uri = function(self, uri, args)
					httpc_request_args = args
					call.uri = uri
					call.request = args
					if self.tls_handshake then
						local ok, err
						if config.legacy_handshake then
							ok, err = self:ssl_handshake(nil, "frank", true)
						else
							ok, err = self:tls_handshake({})
						end
						if not ok then
							return nil, err
						end
					end
					local err = config.connect_err or config.request_err or config.response_body_err
					if err then
						return nil, err
					end
					local res = {
						status = config.response_status,
						reason = config.response_reason,
						headers = config.response_headers,
						body = config.response_body,
					}
					return res, nil
				end,
				close = function(self)
					call.closed = true
				end,
			}
			if config.store_unsupported then
				client.sock.settrustedstore = nil
			end
			return client
		end

		package.preload["resty.http"] = function()
			return {
				new = function()
					return make_httpc()
				end,
				tls_handshake = function()
					return true
				end,
				ssl_handshake = function()
					return true
				end,
			}
		end

		_G.ngx = {
			header = {},
			req = {
				read_body = function()
					read_body_called = true
				end,
				get_body_data = function()
					return get_body_data_return
				end,
				get_headers = function()
					return get_headers_return
				end,
				set_body_data = function(data)
					table.insert(set_body_data_calls, data)
				end,
			},
		}

		plugin = require("apisix.plugins.frank-sender")
	end)

	after_each(function()
		package.loaded["apisix.ssl"] = original_ssl_module
		package.loaded["resty.openssl.x509"] = original_x509_module
		package.loaded["resty.openssl.x509.store"] = original_store_module
		package.preload["resty.openssl.x509"] = original_x509_preload
		package.preload["resty.openssl.x509.store"] = original_store_preload
	end)

	it("delegates regular schema checks to plugin schema", function()
		local conf = { frank_endpoint = "http://frank:8080/api" }

		local ok = plugin.check_schema(conf)

		assert.is_true(ok)
		assert.are.equal(plugin.schema, schema_check_args.schema)
		assert.are.same(conf, schema_check_args.conf)
	end)

	it("delegates metadata schema checks to metadata schema", function()
		local conf = {}

		local ok = plugin.check_schema(conf, "metadata")

		assert.is_true(ok)
		assert.are.equal(plugin.metadata_schema, schema_check_args.schema)
	end)

	it("sends the Frank request to the configured endpoint with TLS verification", function()
		local conf = { frank_endpoint = "https://frank:8080/api/transform" }
		local ctx = {}

		plugin.access(conf, ctx)

		assert.is_true(read_body_called)
		assert.are.equal(conf.frank_endpoint, http_calls[1].uri)
		assert.is_true(httpc_request_args.ssl_verify)
	end)

	it("allows explicitly disabling Frank TLS verification", function()
		plugin.access({ frank_endpoint = "https://frank/api", ssl_verify = false }, {})

		assert.is_false(http_calls[1].request.ssl_verify)
	end)

	it("uses configured CA certificates on the Frank connection", function()
		local conf = { frank_endpoint = "https://frank/api", ca_certs = { "ca-one", "ca-two" } }

		assert.is_true(plugin.check_schema(conf))
		plugin.access(conf, {})

		assert.is_true(http_calls[1].request.ssl_verify)
		assert.are.same({ "ca-one", "ca-two" }, http_calls[1].ca_store)
		assert.are.equal(1, #set_body_data_calls)
	end)

	it("rejects invalid CA configurations", function()
		local cases = {
			{ frank_endpoint = "https://frank/api", ca_certs = { "invalid" } },
			{ frank_endpoint = "https://frank/api", ca_certs = { "ca" }, ssl_verify = false },
			{ frank_endpoint = "http://frank/api", ca_certs = { "ca" } },
		}
		for _, conf in ipairs(cases) do
			local ok, err = plugin.check_schema(conf)
			assert.is_false(ok)
			assert.is_string(err)
		end
	end)

	it("fails closed if the Frank CA store cannot be installed", function()
		httpc_config.store_err = "store unavailable"

		plugin.access({ frank_endpoint = "https://frank/api", ca_certs = { "ca" } }, {})

		assert.are.same({ status = 502 }, exit_response)
		assert.are.equal("failed to set Frank CA store: store unavailable", error_logs[1][3])
		assert.are.equal(0, #set_body_data_calls)
	end)

	it("fails closed if the runtime cannot set a CA store", function()
		httpc_config.store_unsupported = true

		plugin.access({ frank_endpoint = "https://frank/api", ca_certs = { "ca" } }, {})

		assert.are.same({ status = 502 }, exit_response)
		assert.are.equal("failed to set Frank CA store: per-connection CA certificates are not supported by this runtime",
			error_logs[1][3])
		assert.are.equal(0, #set_body_data_calls)
	end)

	it("applies the CA store with the legacy TLS handshake", function()
		httpc_config.legacy_handshake = true

		plugin.access({ frank_endpoint = "https://frank/api", ca_certs = { "ca" } }, {})

		assert.are.same({ "ca" }, http_calls[1].ca_store)
		assert.are.equal(1, #set_body_data_calls)
	end)

	it("sends request with method, path, and headers from the incoming request", function()
		get_method_return = "POST"
		get_headers_return = { ["Content-Type"] = "text/xml" }
		local conf = { frank_endpoint = "http://frank:8080/api/transform" }
		local ctx = {}

		plugin.access(conf, ctx)

		assert.are.same("POST", httpc_request_args.method)
		assert.are.equal(conf.frank_endpoint, http_calls[1].uri)
		assert.are.same({
			["content-type"] = "text/xml", ["accept-encoding"] = "identity",
		}, httpc_request_args.headers)
	end)

	it("includes request body when present", function()
		get_body_data_return = "<input>hello</input>"
		local conf = { frank_endpoint = "http://frank:8080/api/transform" }
		local ctx = {}

		plugin.access(conf, ctx)

		assert.are.same("<input>hello</input>", httpc_request_args.body)
	end)

	it("uses the configured API key for Frank without changing the incoming headers", function()
		get_headers_return = { ["X-Api-Key"] = "client-key" }
		local conf = { frank_endpoint = "http://frank/api", api_key = "frank-key" }

		plugin.access(conf, {})

		assert.are.equal("frank-key", http_calls[1].request.headers["x-api-key"])
		assert.are.equal("client-key", get_headers_return["X-Api-Key"])
	end)

	it("preserves an incoming API key when no key is configured", function()
		get_headers_return = { ["X-Api-Key"] = "client-key" }

		plugin.access({ frank_endpoint = "http://frank/api" }, {})

		assert.are.equal("client-key", http_calls[1].request.headers["x-api-key"])
	end)

	it("omits body field when request has no body", function()
		get_body_data_return = nil
		local conf = { frank_endpoint = "http://frank:8080/api/transform" }
		local ctx = {}

		plugin.access(conf, ctx)

		assert.is_nil(httpc_request_args.body)
	end)

	it("passes query string from Frank endpoint URL when present", function()
		local conf = { frank_endpoint = "http://frank:8080/api/transform?action=run" }
		local ctx = {}

		plugin.access(conf, ctx)

		assert.are.equal("http://frank:8080/api/transform?action=run", http_calls[1].uri)
	end)

	it("does not add a query string when the Frank endpoint has none", function()
		local conf = { frank_endpoint = "http://frank:8080/api/transform" }
		local ctx = {}

		plugin.access(conf, ctx)

		assert.are.equal("http://frank:8080/api/transform", http_calls[1].uri)
	end)

	it("replaces the request body with Frank's response body on success", function()
		httpc_config.response_body = "<transformed>yes</transformed>"
		local conf = { frank_endpoint = "http://frank:8080/api/transform" }
		local ctx = {}

		plugin.access(conf, ctx)

		assert.are.same(1, #set_body_data_calls)
		assert.are.same("<transformed>yes</transformed>", set_body_data_calls[1])
	end)

	it("logs an error when Frank returns a non-200 status", function()
		httpc_config.response_status = 500
		httpc_config.response_reason = "Internal Server Error"
		local conf = { frank_endpoint = "http://frank:8080/api/transform" }
		local ctx = {}

		plugin.access(conf, ctx)

		assert.is_true(#error_logs > 0)
	end)

	it("uses one-shot HTTP requests instead of keeping connections alive", function()
		local conf = { frank_endpoint = "http://frank:8080/api/transform" }
		local ctx = {}

		plugin.access(conf, ctx)

		assert.is_false(httpc_request_args.keepalive)
	end)

	local function post_upstream_context()
		return {
			upstream_scheme = "http",
			picked_server = { host = "192.0.2.1", port = 8080 },
			upstream_conf = { timeout = { connect = 1, send = 2, read = 3 } },
			matched_route = { value = {} },
			var = {
				upstream_host = "upstream.example:8080",
				upstream_uri = "/rewritten?x=1",
				request_uri = "/original?x=1",
				uri = "/original",
				is_args = "?",
				args = "x=1",
				remote_addr = "192.0.2.2",
				proxy_add_x_forwarded_for = "192.0.2.2",
			},
		}
	end

	local function configure_responses(status, headers)
		response_configs = {
			{
				response_status = status or 200,
				response_headers = headers or { ["Content-Type"] = "application/json" },
				response_body = '{"upstream":true}',
			},
			{
				response_status = 200,
				response_headers = { ["Content-Type"] = "text/plain" },
				response_body = "transformed response",
			},
		}
	end

	it("does not call Frank from access in post-upstream mode", function()
		plugin.access({ phase = "post-upstream" }, {})

		assert.is_false(read_body_called)
		assert.are.equal(0, #http_calls)
	end)

	it("does not proxy again in pre-upstream mode", function()
		plugin.before_proxy({ phase = "pre-upstream" }, {})
		plugin.before_proxy({}, {})

		assert.are.equal(0, #http_calls)
	end)

	it("transforms the selected upstream response in before_proxy, not body_filter", function()
		configure_responses(201, {
			["Content-Type"] = "application/json",
			["Content-Length"] = "999",
			["ETag"] = '"old"',
			["Connection"] = "keep-alive, X-Internal",
			["X-Internal"] = "private",
			["X-Upstream"] = "preserved",
		})
		get_body_data_return = "client request"
		get_headers_return = {
			["Content-Type"] = "text/plain",
			["Content-Length"] = "999",
			["consumer"] = "consumer1",
			["Content-Encoding"] = "gzip",
			["Range"] = "bytes=0-5",
		}
		local conf = { phase = "post-upstream", frank_endpoint = "http://frank:8080/api?mode=response" }

		plugin.before_proxy(conf, post_upstream_context())

		assert.is_nil(plugin.body_filter)
		assert.are.equal(2, #http_calls)
		assert.are.equal("http://192.0.2.1:8080/rewritten?x=1", http_calls[1].uri)
		assert.are.same({ 1000, 2000, 3000 }, http_calls[1].timeouts)
		assert.are.equal("client request", http_calls[1].request.body)
		assert.are.equal("upstream.example:8080", http_calls[1].request.headers.host)
		assert.are.equal("identity", http_calls[1].request.headers["accept-encoding"])
		assert.is_nil(http_calls[1].request.headers.range)
		assert.are.equal(#"client request", http_calls[1].request.headers["content-length"])
		assert.are.equal(conf.frank_endpoint, http_calls[2].uri)
		assert.is_true(http_calls[2].request.ssl_verify)
		assert.are.equal('{"upstream":true}', http_calls[2].request.body)
		assert.are.equal("application/json", http_calls[2].request.headers["content-type"])
		assert.are.equal("consumer1", http_calls[2].request.headers.consumer)
		assert.is_nil(http_calls[2].request.headers["content-encoding"])
		assert.is_nil(http_calls[2].request.headers.range)
		assert.are.same({ status = 201, body = "transformed response" }, exit_response)
		assert.are.equal("text/plain", ngx.header["content-type"])
		assert.are.equal(#"transformed response", ngx.header["content-length"])
		assert.are.equal("preserved", ngx.header["x-upstream"])
		assert.is_nil(ngx.header.etag)
		assert.is_nil(ngx.header.connection)
		assert.is_nil(ngx.header["x-internal"])
		assert.are.equal(0, #set_body_data_calls)
		assert.is_false(http_calls[1].request.keepalive)
		assert.is_false(http_calls[2].request.keepalive)
	end)

	it("sends the configured API key to Frank but not to the upstream", function()
		configure_responses()
		get_headers_return = { ["X-Api-Key"] = "client-key" }

		plugin.before_proxy({
			phase = "post-upstream",
			frank_endpoint = "http://frank/api",
			api_key = "frank-key",
		}, post_upstream_context())

		assert.are.equal("client-key", http_calls[1].request.headers["x-api-key"])
		assert.are.equal("frank-key", http_calls[2].request.headers["x-api-key"])
		assert.are.equal(200, exit_response.status)
	end)

	it("applies Frank's custom CA only to the Frank connection after upstream", function()
		configure_responses()
		plugin.before_proxy({
			phase = "post-upstream",
			frank_endpoint = "https://frank/api",
			ca_certs = { "frank-ca" },
		}, post_upstream_context())

		assert.is_nil(http_calls[1].ca_store)
		assert.are.same({ "frank-ca" }, http_calls[2].ca_store)
		assert.is_true(http_calls[2].request.ssl_verify)
		assert.are.equal(200, exit_response.status)
	end)

	it("disables verification only for the Frank connection when requested", function()
		configure_responses()
		local ctx = post_upstream_context()
		ctx.upstream_scheme = "https"
		ctx.upstream_conf.tls = { verify = true }

		plugin.before_proxy({
			phase = "post-upstream",
			frank_endpoint = "https://frank/api",
			ssl_verify = false,
		}, ctx)

		assert.is_true(http_calls[1].request.ssl_verify)
		assert.is_false(http_calls[2].request.ssl_verify)
		assert.are.equal(200, exit_response.status)
	end)

	it("uses the original request URI and route timeout when there is no rewrite", function()
		configure_responses()
		local ctx = post_upstream_context()
		ctx.var.upstream_uri = ""
		ctx.matched_route.value.timeout = { connect = 4, send = 5, read = 6 }

		plugin.before_proxy({ phase = "post-upstream", frank_endpoint = "http://frank/api" }, ctx)

		assert.are.equal("http://192.0.2.1:8080/original?x=1", http_calls[1].uri)
		assert.are.same({ 4000, 5000, 6000 }, http_calls[1].timeouts)
	end)

	it("honors HTTPS verification and upstream SNI", function()
		configure_responses()
		local ctx = post_upstream_context()
		ctx.upstream_scheme = "https"
		ctx.upstream_conf.tls = { verify = true }

		plugin.before_proxy({ phase = "post-upstream", frank_endpoint = "http://frank/api" }, ctx)

		assert.are.equal("https://192.0.2.1:8080/rewritten?x=1", http_calls[1].uri)
		assert.is_true(http_calls[1].request.ssl_verify)
		assert.are.equal("upstream.example", http_calls[1].request.ssl_server_name)
	end)

	it("preserves IPv6 upstream addresses and query strings in the request URL", function()
		configure_responses()
		local ctx = post_upstream_context()
		ctx.picked_server.host = "2001:db8::1"

		plugin.before_proxy({ phase = "post-upstream", frank_endpoint = "http://frank/api" }, ctx)

		assert.are.equal("http://[2001:db8::1]:8080/rewritten?x=1", http_calls[1].uri)
	end)

	for _, certificate_source in ipairs({ "inline", "reference" }) do
		it("passes the " .. certificate_source .. " upstream client certificate to the HTTP client", function()
			configure_responses()
			package.loaded["apisix.ssl"] = {
				fetch_cert = function(host, cert) return "parsed:" .. cert end,
				fetch_pkey = function(host, key) return "parsed:" .. key end,
			}
			local ctx = post_upstream_context()
			ctx.upstream_scheme = "https"
			if certificate_source == "inline" then
				ctx.upstream_conf.tls = { client_cert = "test-cert", client_key = "test-key" }
			else
				ctx.upstream_conf.tls = { client_cert_id = "client-ssl" }
				ctx.upstream_ssl = { cert = "test-cert", key = "test-key" }
			end

			plugin.before_proxy({ phase = "post-upstream", frank_endpoint = "http://frank/api" }, ctx)

			assert.are.equal("parsed:test-cert", http_calls[1].request.ssl_cert)
			assert.are.equal("parsed:test-key", http_calls[1].request.ssl_key)
		end)
	end

	it("does not transform responses that cannot carry a body", function()
		local conf = { phase = "post-upstream", frank_endpoint = "http://frank/api" }
		for _, status in ipairs({ 204, 205, 304 }) do
			http_calls = {}
			configure_responses(status)

			plugin.before_proxy(conf, post_upstream_context())

			assert.are.equal(1, #http_calls)
			assert.are.same({ status = status }, exit_response)
		end
	end)

	it("preserves HEAD response headers without calling Frank", function()
		get_method_return = "HEAD"
		configure_responses(200, { ["Content-Length"] = "123" })

		plugin.before_proxy({ phase = "post-upstream", frank_endpoint = "http://frank/api" },
			post_upstream_context())

		assert.are.equal(1, #http_calls)
		assert.are.same({ status = 200 }, exit_response)
		assert.are.equal("123", ngx.header["content-length"])
	end)

	it("returns a logged 502 for connection, request and body-read failures", function()
		for _, failure in ipairs({ "connect_err", "request_err", "response_body_err" }) do
			http_calls = {}
			httpc_config[failure] = "test failure"
			if failure == "response_body_err" then
				httpc_config.response_body = nil
			end

			plugin.access({ frank_endpoint = "http://frank/api" }, {})

			assert.are.equal(502, exit_response.status)
			assert.is_true(http_calls[1].closed)
			assert.are.equal(0, #set_body_data_calls)
			assert.is_true(#error_logs > 0)
			httpc_config[failure] = nil
		end
	end)

	it("does not call Frank if fetching the upstream fails", function()
		configure_responses()
		response_configs[1].request_err = "upstream unavailable"

		plugin.before_proxy({ phase = "post-upstream", frank_endpoint = "http://frank/api" },
			post_upstream_context())

		assert.are.equal(1, #http_calls)
		assert.are.equal(502, exit_response.status)
		assert.is_true(#error_logs > 0)
	end)

	it("does not emit the original body when Frank rejects a response", function()
		configure_responses()
		response_configs[2].response_status = 500

		plugin.before_proxy({ phase = "post-upstream", frank_endpoint = "http://frank/api" },
			post_upstream_context())

		assert.are.same({ status = 502 }, exit_response)
		assert.is_true(#error_logs > 0)
	end)

	for _, failure in ipairs({ "connect_err", "response_body_err" }) do
		it("closes the upstream connection and skips Frank on upstream " .. failure, function()
			configure_responses()
			response_configs[1][failure] = "upstream failure"
			if failure == "response_body_err" then
				response_configs[1].response_body = nil
			end

			plugin.before_proxy({ phase = "post-upstream", frank_endpoint = "http://frank/api" },
				post_upstream_context())

			assert.are.equal(1, #http_calls)
			assert.is_true(http_calls[1].closed)
			assert.are.same({ status = 502 }, exit_response)
			assert.are.equal("upstream failure", error_logs[1][3])
			assert.are.equal(0, #set_body_data_calls)
		end)
	end

	for _, failure in ipairs({ "connect_err", "request_err", "response_body_err" }) do
		it("does not leak the upstream response on Frank " .. failure, function()
			configure_responses()
			response_configs[2][failure] = "transformer failure"
			if failure == "response_body_err" then
				response_configs[2].response_body = nil
			end

			plugin.before_proxy({ phase = "post-upstream", frank_endpoint = "http://frank/api" },
				post_upstream_context())

			assert.are.equal(2, #http_calls)
			assert.is_false(http_calls[1].request.keepalive)
			assert.is_true(http_calls[2].closed)
			assert.are.same({ status = 502 }, exit_response)
			assert.are.equal("transformer failure", error_logs[1][3])
		end)
	end

	it("returns an empty transformed body without restoring the upstream payload", function()
		configure_responses()
		response_configs[2].response_body = ""

		plugin.before_proxy({ phase = "post-upstream", frank_endpoint = "http://frank/api" },
			post_upstream_context())

		assert.are.same({ status = 200, body = "" }, exit_response)
		assert.are.equal(0, ngx.header["content-length"])
		assert.are.equal(2, #http_calls)
	end)

	it("rejects unsupported protocols and unexpected encoded upstream bodies", function()
		local conf = { phase = "post-upstream", frank_endpoint = "http://frank/api" }
		local ctx = post_upstream_context()
		ctx.upstream_scheme = "grpc"

		plugin.before_proxy(conf, ctx)

		assert.are.equal(0, #http_calls)
		assert.are.equal(502, exit_response.status)

		configure_responses(200, { ["Content-Encoding"] = "gzip" })
		plugin.before_proxy(conf, post_upstream_context())

		assert.are.equal(1, #http_calls)
		assert.are.equal(502, exit_response.status)
	end)

	it("reports request body read failures without sending a partial request", function()
		get_body_err = "cannot read body file"

		plugin.access({ frank_endpoint = "http://frank/api" }, {})

		assert.are.equal(0, #http_calls)
		assert.are.equal(502, exit_response.status)
		assert.is_true(#error_logs > 0)
	end)
end)
