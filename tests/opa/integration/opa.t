use Test::Nginx::Socket 'no_plan';
use Gateway;
run_tests();

__DATA__

=== TEST 1: the patched plugin forwards the body to the policy server
--- request
POST /any/opa-auth
{"allow":true,"subject":"alice"}
--- more_headers
Content-Type: application/json
--- error_code: 200
--- response_body_like: alice

=== TEST 2: a negative policy decision blocks the request
--- request
POST /any/opa-auth
{"allow":false}
--- more_headers
Content-Type: application/json
--- error_code: 403
