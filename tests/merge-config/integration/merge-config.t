use Test::Nginx::Socket 'no_plan';
use Gateway;
run_tests();

__DATA__

=== TEST 1: the first merged route reaches the upstream
--- request
GET /from-config1
--- error_code: 200
--- response_body_like: "method": "GET"

=== TEST 2: the second merged route reaches the upstream
--- request
GET /from-config2
--- error_code: 200
--- response_body_like: "method": "GET"
