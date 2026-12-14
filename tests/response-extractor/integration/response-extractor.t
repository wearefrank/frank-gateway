use Test::Nginx::Socket 'no_plan';
use GatewayLogs qw(setup_stdout_logger_tests);

no_shuffle();
no_root_location();
setup_stdout_logger_tests();
run_tests();

__DATA__

=== TEST 1: extracted JSONPath values are available as structured log fields
--- request
GET /integration-extraction
--- more_headers
X-Test-Ip: 192.0.2.10
--- error_code: 200
--- response_body_like: "X-Test-Ip":\s*"192\.0\.2\.10"
--- expected_log_body eval
{
    request_id => '$test_id',
    ip => ['192.0.2.10'],
}
