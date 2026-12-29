package GatewayLogs;

use strict;
use warnings;
use Exporter 'import';
use JSON::PP qw(decode_json);
use Test::More;
use Test::Nginx::Socket ();
use Time::HiRes qw(time sleep);

our @EXPORT_OK = qw(setup_stdout_logger_tests);

sub read_log_entry {
    my ($test_id) = @_;
    my $deadline = time() + 5;

    while (time() < $deadline) {
        open my $log, '<', '/gateway-logs/gateway-stdout.log'
            or die "Cannot open gateway stdout log: $!";
        while (my $line = <$log>) {
            my $is_complete_line = substr($line, -1) eq "\n";
            my $contains_test_id = index($line, $test_id) != -1;
            next unless $is_complete_line;
            next unless $contains_test_id;
            my $entry = eval { decode_json($line) };
            die "Invalid JSON console log for $test_id: $@ ($line)"
                unless ref($entry) eq 'HASH';
            return $entry if ($entry->{request_id} // '') eq $test_id;
        }
        close $log or die "Cannot close gateway stdout log: $!";
        sleep 0.05;
    }

    die "No gateway stdout entry for $test_id within 5 seconds";
}

sub check_fields {
    my ($actual, $expected, $variables, $path) = @_;
    if (ref($expected) eq 'HASH') {
        return unless is(ref($actual), 'HASH', "$path is an object");
        for my $key (sort keys %$expected) {
            if (!defined $expected->{$key}) {
                ok(!exists $actual->{$key}, "$path.$key is omitted");
            } else {
                check_fields($actual->{$key}, $expected->{$key}, $variables, "$path.$key");
            }
        }
    } elsif (ref($expected) eq 'Regexp') {
        like($actual, $expected, $path);
    } else {
        if (!ref($expected) && exists $variables->{$expected}) {
            $expected = $variables->{$expected};
        }
        is_deeply($actual, $expected, $path);
    }
}

sub check_log_entry {
    my ($block, $body, $request_index, $repeat_index, $dry_run) = @_;
    return if $dry_run;

    subtest $block->name . ' - logged content' => sub {
        my $expected = $block->expected_log_body;
        die "expected_log_body must be a hash reference" unless ref($expected) eq 'HASH';
        check_fields(read_log_entry($block->test_id), $expected, {
            '$test_id' => $block->test_id,
            '$response_body' => $body,
        }, 'log');
    };
}

sub setup_stdout_logger_tests {
    my $run_id = join '-', time(), $$, int(rand(1_000_000));
    my $block_number = 0;

    Test::Nginx::Socket::add_block_preprocessor(sub {
        my $block = shift;
        $block->set_value('test_id', "$run_id-" . ++$block_number);
        my $headers = $block->more_headers;
        if (defined $headers && $headers =~ /\S/) {
            $headers .= "\n";
        } else {
            $headers = '';
        }
        $headers .= 'X-Test-Id: ' . $block->test_id;
        $block->set_value('more_headers', $headers);
        $block->set_value('config', <<'_END_');
    location / {
        proxy_pass http://gateway:9080;
    }
_END_
    });
    Test::Nginx::Socket::add_response_body_check(\&check_log_entry);
}

1;
