use Test::Nginx::Socket 'no_plan';
use Gateway;
run_tests();

__DATA__

=== TEST 1: the shared token client replaces a caller-supplied Authorization header
--- request
GET /generic-oauth/anything
--- more_headers
Authorization: Bearer caller-token
--- error_code: 200
--- response_body_like: "Authorization": "Bearer oauth-test"
