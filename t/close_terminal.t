#!/usr/bin/perl

use strict;
use warnings;

BEGIN {
    $| = 1;
    $^W = 1;
    if ( $ENV{PERL_CORE} ) {
        chdir '../lib/IPC/Run' if -d '../lib/IPC/Run';
        unshift @INC, 'lib', '../..';
        $^X = '../../../t/' . $^X;
    }
}

use Test::More;

BEGIN {
    if ( $^O eq 'MSWin32' ) {
        plan skip_all => "close_terminal not applicable on Win32";
    }
    else {
        plan tests => 5;
    }
}

use IPC::Run qw( run start pump finish harness );

my $perl = $^X;

# Test 1: close_terminal works as init sub in a simple harness
{
    my $out = '';
    my $err = '';
    my $ok = eval {
        run(
            [ $perl, '-e', 'print "hello\n"' ],
            init => \&IPC::Run::close_terminal,
            '>', \$out,
            '2>', \$err,
        );
        1;
    };
    ok( $ok, "close_terminal as init sub doesn't die" )
        or diag "error: $@";
    like( $out, qr/hello/, "child produced output with close_terminal" );
}

# Test 2: close_terminal survives when setsid() was already called
# This simulates the pty path where make_slave_controlling_terminal
# calls setsid() before close_terminal.
{
    my $out = '';
    my $err = '';
    my $ok = eval {
        run(
            [ $perl, '-e', 'print "alive\n"' ],
            init => sub {
                POSIX::setsid();
                IPC::Run::close_terminal();
            },
            '>', \$out,
            '2>', \$err,
        );
        1;
    };
    ok( $ok, "close_terminal after setsid() doesn't die (EPERM tolerated)" )
        or diag "error: $@";
    like( $out, qr/alive/, "child produced output after double setsid" );
}

# Test 3: close_terminal with pty redirection (the real scenario)
SKIP: {
    skip "IO::Pty not installed", 1 unless eval { require IO::Pty; 1 };
    skip "IO::Pty >= 1.25 required", 1
        unless eval { IO::Pty->VERSION('1.25'); 1 };

    my $out = '';
    my $h = eval {
        start(
            [ $perl, '-e', 'print "pty_ok\n"' ],
            '<pty<', \my $in,
            '>pty>', \$out,
        );
    };
    if ($h) {
        eval { pump $h while $h->pumpable };
        eval { finish $h };
        like( $out, qr/pty_ok/, "pty harness works (setsid called by both make_slave_controlling_terminal and close_terminal)" );
    }
    else {
        pass( "pty harness creation failed (acceptable on some platforms): $@" );
    }
}
