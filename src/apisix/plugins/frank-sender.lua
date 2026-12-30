local core = require("apisix.core")
local http = require("resty.http")
local ngx = ngx
local ngx_request = ngx.req
local set_request_body_data = ngx_request.set_body_data

local plugin_name = "frank-sender"

local schema = {
	type = "object",
	properties = {
		frank_endpoint = {
			type = "string"
		},
		api_key = {
			type = "string",
			minLength = 1,
		},
		ssl_verify = {
			type = "boolean",
			default = true,
		},
		ca_certs = {
			type = "array",
			minItems = 1,
			items = { type = "string", minLength = 1 },
		},
		phase = {
			type = "string",
			enum = {"pre-upstream", "post-upstream"},
			default = "pre-upstream"
		}
	},
	required = { "frank_endpoint" },
	encrypt_fields = { "api_key" },
}

local metadata_schema = {}
local ca_store_cache = setmetatable({}, { __mode = "k" })

local function get_ca_store(configuration)
	local store = ca_store_cache[configuration]
	if store then
		return store
	end

	local x509 = require("resty.openssl.x509")
	local x509_store = require("resty.openssl.x509.store")
	local error_message
	store, error_message = x509_store.new()
	if not store then
		return nil, error_message
	end
	for _, pem in ipairs(configuration.ca_certs) do
		local cert
		cert, error_message = x509.new(pem, "PEM")
		if not cert then
			return nil, "invalid CA certificate: " .. error_message
		end
		local ok
		ok, error_message = store:add(cert)
		if not ok then
			return nil, "failed to add CA certificate: " .. error_message
		end
	end
	ca_store_cache[configuration] = store
	return store
end

local _M = {
	version = 0.1,
	priority = 1,
	name = plugin_name,
	schema = schema,
	metadata_schema = metadata_schema,
}

function _M.check_schema(configuration, schema_type)
	if schema_type == core.schema.TYPE_METADATA then
		return core.schema.check(metadata_schema, configuration)
	end
	local ok, error_message = core.schema.check(schema, configuration)
	if not ok then
		return ok, error_message
	end
	if configuration.ca_certs then
		if configuration.ssl_verify == false then
			return false, "ca_certs requires ssl_verify to be enabled"
		end
		if not configuration.frank_endpoint:match("^https://") then
			return false, "ca_certs requires an HTTPS frank_endpoint"
		end
		local store
		store, error_message = get_ca_store(configuration)
		if not store then
			return false, error_message
		end
	end
	return true
end
-- Connection-specific header filtering: https://www.rfc-editor.org/rfc/rfc9110.html#section-7.6.1
local headers_not_forwarded_to_next_hop = {
	"connection", "keep-alive", "proxy-authenticate", "proxy-authorization",
	"te", "trailer", "transfer-encoding", "upgrade",
}

local function copy_and_filter_hop_by_hop_headers(source_headers)
	local filtered_headers = {}
	for header_name, header_value in pairs(source_headers) do
		filtered_headers[header_name:lower()] = header_value
	end
	local connection_header = filtered_headers.connection
	if type(connection_header) == "table" then
		connection_header = table.concat(connection_header, ",")
	end
	for header_name in (connection_header or ""):gmatch("[^,%s]+") do
		filtered_headers[header_name:lower()] = nil
	end
	for _, header_name in ipairs(headers_not_forwarded_to_next_hop) do
		filtered_headers[header_name] = nil
	end
	return filtered_headers
end

local function build_forwarded_request_headers(request_body)
	local forwarded_headers = copy_and_filter_hop_by_hop_headers(ngx_request.get_headers())
	forwarded_headers["content-length"] = request_body and #request_body or nil
	forwarded_headers.expect = nil
	forwarded_headers["accept-encoding"] = "identity"
	return forwarded_headers
end

local function send_http_request(request_url, request_options, timeout_configuration, ca_store)
	local http_client = http.new()
	if timeout_configuration then
		http_client:set_timeouts(timeout_configuration.connect * 1000,
			timeout_configuration.send * 1000, timeout_configuration.read * 1000)
	end
	if ca_store then
		-- The socket exists only after connect, so install the store just before the handshake.
		local function set_trusted_store(client)
			if not client.sock.settrustedstore then
				return nil, "per-connection CA certificates are not supported by this runtime"
			end
			return client.sock:settrustedstore(ca_store.ctx)
		end
		http_client.tls_handshake = function(client, ...)
			local ok, error_message = set_trusted_store(client)
			if not ok then
				return nil, "failed to set Frank CA store: " .. error_message
			end
			return http.tls_handshake(client, ...)
		end
		http_client.ssl_handshake = function(client, ...)
			local ok, error_message = set_trusted_store(client)
			if not ok then
				return nil, "failed to set Frank CA store: " .. error_message
			end
			return http.ssl_handshake(client, ...)
		end
	end
	request_options.keepalive = false
	local response, error_message = http_client:request_uri(request_url, request_options)
	if not response then
		http_client:close()
	end
	return response, error_message
end

local function send_request_to_frank(configuration, request_body, source_response_headers)
	local ca_store
	if configuration.ca_certs then
		local error_message
		ca_store, error_message = get_ca_store(configuration)
		if not ca_store then
			return nil, error_message
		end
	end
	local forwarded_headers = build_forwarded_request_headers(request_body)
	forwarded_headers.host = nil
	if configuration.api_key then
		forwarded_headers["x-api-key"] = configuration.api_key
	end
	if source_response_headers then
		forwarded_headers["content-type"] = source_response_headers["content-type"]
		forwarded_headers["content-encoding"] = nil
		forwarded_headers["content-md5"] = nil
		forwarded_headers.digest = nil
		forwarded_headers.range = nil
		forwarded_headers["if-range"] = nil
	end
	local response, error_message = send_http_request(configuration.frank_endpoint, {
		ssl_verify = configuration.ssl_verify ~= false,
		method = core.request.get_method(),
		headers = forwarded_headers,
		body = request_body,
	}, nil, ca_store)
	if not response then
		return nil, error_message
	end
	if response.status ~= 200 then
		return nil, "unexpected Frank response code: " .. response.status
	end
	return response
end

local function build_upstream_request_options(context, request_method)
	local tls_configuration = context.upstream_conf.tls or {}
	if tls_configuration.ca_certs then
		return nil, "unsupported post-upstream TLS configuration: per-upstream ca_certs"
	end
	local request_options = {
		method = request_method,
		ssl_verify = tls_configuration.verify == true,
		ssl_server_name = context.var.upstream_host:gsub(":%d+$", ""),
	}
	if tls_configuration.client_cert or tls_configuration.client_cert_id then
		local apisix_ssl = require("apisix.ssl")
		local client_certificate = tls_configuration.client_cert_id and context.upstream_ssl or {
			cert = tls_configuration.client_cert, key = tls_configuration.client_key,
		}
		local error_message
		request_options.ssl_cert, error_message =
			apisix_ssl.fetch_cert(context.var.upstream_host, client_certificate.cert)
		if not request_options.ssl_cert then
			return nil, "failed to load upstream client certificate: " .. error_message
		end
		request_options.ssl_key, error_message =
			apisix_ssl.fetch_pkey(context.var.upstream_host, client_certificate.key)
		if not request_options.ssl_key then
			return nil, "failed to load upstream client key: " .. error_message
		end
	end
	return request_options
end

local function build_upstream_url(context, selected_server)
	local upstream_path = context.var.upstream_uri
	if not upstream_path or upstream_path == "" then
		upstream_path = context.var.uri .. (context.var.is_args or "") .. (context.var.args or "")
	end

	local upstream_host = selected_server.host
	if upstream_host:find(":", 1, true) and upstream_host:sub(1, 1) ~= "[" then
		upstream_host = "[" .. upstream_host .. "]"
	end
	return context.upstream_scheme .. "://" .. upstream_host .. ":" ..
		selected_server.port .. upstream_path
end

local function send_request_to_upstream(context)
	local upstream_scheme = context.upstream_scheme
	local request_method = core.request.get_method()
	if (upstream_scheme ~= "http" and upstream_scheme ~= "https") or
		request_method == "CONNECT" or
		(context.var.upstream_upgrade and context.var.upstream_upgrade ~= "") then
		return nil, "unsupported post-upstream protocol: " .. (upstream_scheme or "unknown")
	end
	local selected_server = context.picked_server
	if not selected_server then
		return nil, "missing selected upstream"
	end
	local request_options, error_message = build_upstream_request_options(context, request_method)
	if not request_options then
		return nil, error_message
	end

	local request_body
	request_body, error_message = core.request.get_body(nil, context)
	if error_message then
		return nil, "failed to read request body: " .. error_message
	end
	local forwarded_headers = build_forwarded_request_headers(request_body)
	forwarded_headers.host = context.var.upstream_host
	forwarded_headers["x-real-ip"] = context.var.remote_addr
	forwarded_headers["x-forwarded-for"] = context.var.proxy_add_x_forwarded_for
	forwarded_headers.range = nil
	forwarded_headers["if-range"] = nil
	request_options.headers = forwarded_headers
	request_options.body = request_body
	return send_http_request(build_upstream_url(context, selected_server), request_options,
		context.matched_route.value.timeout or context.upstream_conf.timeout)
end

local function fail_with_bad_gateway(message, error_message)
	core.log.error(message, ": ", error_message)
	return core.response.exit(502)
end

function _M.access(configuration, context)
	if configuration.phase == "post-upstream" then
		return
	end
	local request_body, error_message = core.request.get_body(nil, context)
	if error_message then
		return fail_with_bad_gateway("failed to read request body", error_message)
	end
	local frank_response
	frank_response, error_message = send_request_to_frank(configuration, request_body)
	if not frank_response then
		return fail_with_bad_gateway("failed to transform request through Frank", error_message)
	end
	set_request_body_data(frank_response.body)
end



-- Runs before upstream request is send, overrides default sending behavior to let us
-- intercept and transform the upstream response through Frank
-- This currently seems like the only way to process upstream response before it reaches the client
function _M.before_proxy(configuration, context)
	if configuration.phase ~= "post-upstream" then
		return
	end
	local upstream_response, error_message = send_request_to_upstream(context)
	if not upstream_response then
		return fail_with_bad_gateway("failed to fetch upstream response", error_message)
	end

	local response_headers = copy_and_filter_hop_by_hop_headers(upstream_response.headers)
	local request_method = core.request.get_method()
	local response_body
	if upstream_response.status < 200 or upstream_response.status == 206 then
		return fail_with_bad_gateway("unsupported upstream response status", upstream_response.status)
	end
	if request_method ~= "HEAD" and upstream_response.status ~= 204 and
		upstream_response.status ~= 205 and upstream_response.status ~= 304 then
		if response_headers["content-encoding"] and response_headers["content-encoding"] ~= "identity" then
			return fail_with_bad_gateway("cannot transform encoded upstream response",
				response_headers["content-encoding"])
		end
		local transformed_response
		transformed_response, error_message = send_request_to_frank(configuration, upstream_response.body, response_headers)
		if not transformed_response then
			return fail_with_bad_gateway("failed to transform response through Frank", error_message)
		end
		response_body = transformed_response.body
		local transformed_headers =
			copy_and_filter_hop_by_hop_headers(transformed_response.headers)
		response_headers["content-type"] = transformed_headers["content-type"]
		response_headers["content-length"] = #response_body
		response_headers["content-encoding"] = transformed_headers["content-encoding"]
		response_headers.etag = nil
		response_headers["last-modified"] = nil
		response_headers["content-md5"] = nil
		response_headers.digest = nil
		response_headers["content-range"] = nil
		response_headers["accept-ranges"] = nil
	end
	for name, value in pairs(response_headers) do
		ngx.header[name] = value
	end
	return core.response.exit(upstream_response.status, response_body)
end

return _M
