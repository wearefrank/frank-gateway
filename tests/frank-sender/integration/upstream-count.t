use strict;
use warnings;
use HTTP::Tiny;
use Test::More;

$ENV{no_proxy} = $ENV{NO_PROXY} = 'gateway,counting-upstream';
my $http = HTTP::Tiny->new(timeout => 10);
my $sequence = 0;

sub request_id {
    return join('-', time, $$, ++$sequence);
}

sub count_for {
    my ($id) = @_;
    my $response = $http->get("http://counting-upstream:3000/stats/$id");
    is($response->{status}, 200, 'counter is available');
    return $response->{content};
}

subtest 'counter distinguishes duplicate requests' => sub {
    my $id = request_id();
    for (1..2) {
        my $response = $http->post('http://counting-upstream:3000/record', {
            headers => { 'X-Test-Request-Id' => $id },
            content => 'test',
        });
        is($response->{status}, 200, 'fixture received a request');
    }
    is(count_for($id), '2', 'counter records both requests');
};

for my $case (
    { name => 'pre-upstream', path => 'pre', status => 200, body => 'upstream response' },
    { name => 'post-upstream', path => 'post', status => 200, body => 'Consumer 1!' },
    { name => 'failed transformation', path => 'failure', status => 502 },
    { name => 'bodyless upstream response', path => 'empty', status => 204, body => '' },
) {
    subtest $case->{name} => sub {
        my $id = request_id();
        is(count_for($id), '0', 'request ID starts with no upstream calls');
        my $response = $http->post("http://gateway:9080/frank-sender/count/$case->{path}", {
            headers => {
                'X-Test-Request-Id' => $id,
                consumer => 'consumer1',
                'Content-Type' => 'text/plain',
            },
            content => 'original request',
        });
        is($response->{status}, $case->{status}, 'gateway returns the expected status');
        if (exists $case->{body}) {
            is($response->{content} // '', $case->{body}, 'gateway returns the expected body');
        }
        select undef, undef, undef, 0.25;
        is(count_for($id), '1', 'upstream received exactly one request');
    };
}

done_testing();
