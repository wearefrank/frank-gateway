package Gateway;

use strict;
use warnings;
use Test::Nginx::Socket ();

sub import {
    Test::Nginx::Socket::no_shuffle();
    Test::Nginx::Socket::no_root_location();
    Test::Nginx::Socket::add_block_preprocessor(sub {
        my $block = shift;
        $block->set_value('config', <<'_END_');
    location / {
        proxy_pass http://gateway:9080;
    }
_END_
    });
}

1;
