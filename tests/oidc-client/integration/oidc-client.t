use Test::Nginx::Socket 'no_plan';
use Gateway;
run_tests();

__DATA__

=== TEST 1: client credentials acquire an access token for the upstream
--- request
GET /any/oidc-correct
--- error_code: 200
--- response_body_like: "Authorization": "Bearer [^"]+"
