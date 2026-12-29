use Test::Nginx::Socket 'no_plan';

no_shuffle();
no_root_location();

add_block_preprocessor(sub {
    my $block = shift;
    $block->set_value("config", <<'_END_');
    location / {
        proxy_pass http://gateway:9080;
    }
_END_
});

run_tests();

__DATA__

=== TEST 1: a request at the body limit reaches the upstream
--- request eval
"POST /bytes/5\n" . ("a" x 300)
--- error_code: 200
--- response_headers
Content-Length: 5

=== TEST 2: a request above the body limit is rejected
--- request eval
"POST /bytes/5\n" . ("a" x 301)
--- error_code: 413
--- response_body_like: size is too large
