use Test::Nginx::Socket 'no_plan';
use Gateway;
run_tests();

__DATA__

=== TEST 1: a form-encoded token request adds the access token upstream
--- request
GET /any/generic-correct
--- error_code: 200
--- response_body_like: "Authorization": "Bearer [^"]+"
