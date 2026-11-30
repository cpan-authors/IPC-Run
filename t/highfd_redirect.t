#!/usr/bin/env perl

## Test that redirecting to high fd numbers works even when the fd
## number collides with internal pipe fds (SYNC_WRITER_FD, etc.).
## Regression test for _dup2_gently not protecting internal fds.

use strict;
BEGIN { $^W = 1 }

use Test::More;
use POSIX ();

plan skip_all => "Not portable to Win32" if $^O eq 'MSWin32';

use IPC::Run qw(run);

my @kfds = ( 5 .. 15 );
plan tests => scalar @kfds;

for my $kfd (@kfds) {
    my $out    = '';
    my $msg    = "fd${kfd}ok\n";
    my $msglen = length $msg;
    my $ok     = eval {
        run(
            [
                $^X, '-e',
                "use POSIX; POSIX::write($kfd, qq{fd${kfd}ok\\n}, $msglen) or exit 1"
            ],
            "${kfd}>", \$out
        );
    };
    my $err = $@;
    is( $out, $msg, "output captured from child fd $kfd" )
      or diag("eval error: $err");
}
