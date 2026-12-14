use Test::Nginx::Socket 'no_plan';
use Gateway;
run_tests();

__DATA__

=== TEST 1: a positive policy decision allows the request upstream
--- request
GET /authzen/brp
{"token":"trace-allow","authorization":{"action":"read","subject":{"type":"service-account","id":"municipality-case-api","organization":"urn:nl:gov:rotterdam","assurance_level":"substantial","roles":["municipality_caseworker"],"scopes":["brp:read"]},"resource":{"type":"brp-record","id":"bsn:999991234","sensitivity":"high"},"context":{"purpose":"uitvoering-wettelijke-taak","channel":"mtls","loa":"substantial"}}}
--- more_headers
Content-Type: application/json
X-Pdp-Token: test-pdp-secret-123
--- error_code: 200
--- response_body_like: trace-allow

=== TEST 2: a negative policy decision denies the request
--- request
GET /authzen/brp
{"token":"trace-deny","authorization":{"action":"read","subject":{"type":"service-account","id":"municipality-case-api","organization":"urn:nl:gov:rotterdam","assurance_level":"substantial","roles":["municipality_caseworker"],"scopes":["brp:read"]},"resource":{"type":"brp-record","id":"bsn:999991234","sensitivity":"high"},"context":{"purpose":"marketing","channel":"mtls","loa":"substantial"}}}
--- more_headers
Content-Type: application/json
X-Pdp-Token: test-pdp-secret-123
--- error_code: 403
