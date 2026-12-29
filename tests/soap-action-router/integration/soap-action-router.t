use Test::Nginx::Socket 'no_plan';
use Gateway;
run_tests();

__DATA__

=== TEST 1: a matching quoted SOAPAction reaches the upstream
--- request
POST /soap/myservice
soap request
--- more_headers
SOAPAction: "TestAction"
--- error_code: 200
--- response_body_like: soap request

=== TEST 2: a non-matching SOAPAction is forbidden
--- request
POST /soap/myservice
--- more_headers
SOAPAction: urn:other
--- error_code: 403
--- response_body_like: Invalid or missing SOAPAction
