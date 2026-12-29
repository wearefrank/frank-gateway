use Test::Nginx::Socket 'no_plan';
use GatewayLogs qw(setup_stdout_logger_tests);

no_shuffle();
no_root_location();

setup_stdout_logger_tests();
run_tests();

# expected_log_body checks the listed fields; undef requires a field to be absent.
# '$test_id' and '$response_body' refer to this request's ID and HTTP response body.
# Use qr{...} for pattern matching; other values are compared exactly.
__DATA__

=== TEST 1: successful request logs bodies, headers, and labels
--- request
POST /logger/anything
hello gateway
--- more_headers
Content-Type: text/plain
X-Custom-Header: preserved
--- error_code: 200
--- response_body_like: hello gateway
--- expected_log_body eval
{
    request_id => '$test_id',
    log_type => 'Info',
    labels => { service => 'test-gateway', log_type => 'Info' },
    context => { route_id => '2', enabled => JSON::PP::true, attempts => 3 },
    request => {
        method => 'POST', uri => '/logger/anything', body => 'hello gateway',
        headers => {
            'x-test-id' => '$test_id',
            'content-type' => 'text/plain',
            'x-custom-header' => 'preserved',
        },
    },
    response => {
        status => '200', body => '$response_body',
        headers => { 'content-type' => qr{application/json} },
    },
}

=== TEST 2: client error is logged as a warning
--- request
GET /logger/status/404
--- error_code: 404
--- response_body_like: (?s).*
--- expected_log_body eval
{
    request_id => '$test_id',
    log_type => 'Warn',
    labels => { service => 'test-gateway', log_type => 'Warn' },
    context => { route_id => '2', enabled => JSON::PP::true, attempts => 3 },
    request => {
        method => 'GET', uri => '/logger/status/404', body => undef,
        headers => { 'x-test-id' => '$test_id' },
    },
    response => {
        status => '404', body => '$response_body',
        headers => { 'content-type' => qr{application/json} },
    },
}

=== TEST 3: upstream error is logged as an error
--- request
GET /logger/status/503
--- error_code: 503
--- response_body_like: (?s).*
--- expected_log_body eval
{
    request_id => '$test_id',
    log_type => 'Error',
    labels => { service => 'test-gateway', log_type => 'Error' },
    context => { route_id => '2', enabled => JSON::PP::true, attempts => 3 },
    request => {
        method => 'GET', uri => '/logger/status/503', body => undef,
        headers => { 'x-test-id' => '$test_id' },
    },
    response => {
        status => '503', body => '$response_body',
        headers => { 'content-type' => qr{application/json} },
    },
}

=== TEST 4: disabled capture omits headers and response body
--- request
GET /logger-private/status/200
--- error_code: 200
--- expected_log_body eval
{
    request_id => '$test_id',
    log_type => 'Info',
    labels => { service => 'test-gateway', log_type => 'Info' },
    context => { route_id => '3', enabled => JSON::PP::true, attempts => 3 },
    request => {
        method => 'GET', uri => '/logger-private/status/200',
        body => undef, headers => undef,
    },
    response => { status => '200', body => undef, headers => undef },
}

=== TEST 5: expression captures request body but skips successful response body
--- request
POST /logger-conditional/anything?capture=1
conditional body
--- error_code: 200
--- response_body_like: conditional body
--- expected_log_body eval
{
    request_id => '$test_id',
    log_type => 'Info',
    labels => { service => 'test-gateway', log_type => 'Info' },
    context => { route_id => '4', enabled => JSON::PP::true, attempts => 3 },
    request => {
        method => 'POST', uri => '/logger-conditional/anything?capture=1',
        body => 'conditional body', headers => { 'x-test-id' => '$test_id' },
    },
    response => {
        status => '200', body => undef,
        headers => { 'content-type' => qr{application/json} },
    },
}

=== TEST 6: expression captures error response body
--- request
GET /logger-conditional/status/404
--- error_code: 404
--- expected_log_body eval
{
    request_id => '$test_id',
    log_type => 'Warn',
    labels => { service => 'test-gateway', log_type => 'Warn' },
    context => { route_id => '4', enabled => JSON::PP::true, attempts => 3 },
    request => {
        method => 'GET', uri => '/logger-conditional/status/404', body => undef,
        headers => { 'x-test-id' => '$test_id' },
    },
    response => {
        status => '404', body => '$response_body',
        headers => { 'content-type' => qr{application/json} },
    },
}

=== TEST 7: multiline body is escaped into one valid JSON log line
--- request
POST /logger/anything
hello "gateway"
path: C:\logs
--- error_code: 200
--- response_body_like: gateway
--- expected_log_body eval
{
    request_id => '$test_id',
    log_type => 'Info',
    labels => { service => 'test-gateway', log_type => 'Info' },
    context => { route_id => '2', enabled => JSON::PP::true, attempts => 3 },
    request => {
        method => 'POST', uri => '/logger/anything',
        body => "hello \"gateway\"\npath: C:\\logs",
        headers => { 'x-test-id' => '$test_id' },
    },
    response => {
        status => '200', body => '$response_body',
        headers => { 'content-type' => qr{application/json} },
    },
}
