use Test::Nginx::Socket 'no_plan';
use Gateway;
run_tests();

__DATA__

=== TEST 1: a request without a client certificate is rejected
--- request
GET /anything
--- error_code: 401
--- response_body_like: Client certificate required
