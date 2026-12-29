use Test::Nginx::Socket 'no_plan';
use Gateway;
run_tests();

__DATA__

=== TEST 1: a JSON token request adds the access token upstream
--- request
GET /any/jwt-correct
--- error_code: 200
--- response_body_like: "Authorization": "Bearer [^"]+"
