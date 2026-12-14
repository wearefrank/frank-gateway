use Test::Nginx::Socket 'no_plan';
use Gateway;
run_tests();

__DATA__

=== TEST 1: a request without an FSC access token is denied
--- request
GET /fsc/anything
--- error_code: 401
--- response_headers
Fsc-Error-Code: ERROR_CODE_ACCESS_TOKEN_MISSING
--- response_body_like: Access token is missing
