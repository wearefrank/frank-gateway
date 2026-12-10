use Test::Nginx::Socket 'no_plan';
use Gateway;
run_tests();

__DATA__

=== TEST 1: the Frank response replaces the request body sent upstream
--- request
POST /frank-sender
hello frank
--- more_headers
consumer: consumer1
--- error_code: 200
--- response_body_like: Consumer 1!
