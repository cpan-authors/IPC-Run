#!/usr/bin/perl

BEGIN { $^W = 1 }

use strict;
use Test::More;

use POSIX ();
use IPC::Run qw( run start pump finish close_terminal );

## close_terminal() is a documented, exported API function used as (or in) an
## init sub to detach a child from the controlling terminal.  It calls
## POSIX::setsid(), then closes STDIN/STDOUT/STDERR so IPC::Run can reassign
## fds 0-2 to pipes or ptys.

##
## Skip on Win32 — setsid/fork are not available.
##
plan skip_all => 'close_terminal is not meaningful on Win32'
    if $^O eq 'MSWin32';

plan tests => 10;

##
## Test 1-2: basic run() with init => \&close_terminal succeeds and captures output
##
{
    my $out = '';
    my $ok  = eval {
        run(
            [ $^X, '-e', 'print "hello from child\n"' ],
            init => \&close_terminal,
            '>', \$out,
        );
        1;
    };
    ok( $ok, 'run() with init => close_terminal succeeds' )
        or diag "error: $@";
    like( $out, qr/hello from child/, 'child output captured after close_terminal' );
}

##
## Test 3: child gets a new session ID (proves setsid worked)
##
{
    my $out = '';
    run(
        [ $^X, '-MPOSIX', '-e', 'print POSIX::getpgrp(), "\n"' ],
        init => \&close_terminal,
        '>', \$out,
    );
    chomp $out;

    my $parent_pgrp = POSIX::getpgrp();
    isnt( $out, $parent_pgrp,
        'child process group differs from parent (setsid created new session)' );
}

##
## Test 4-5: close_terminal works with stdin redirection too
##
{
    my $input = "ping\n";
    my $out   = '';
    my $ok = eval {
        run(
            [ $^X, '-e', 'my $line = <STDIN>; chomp $line; print "got:$line\n"' ],
            init => \&close_terminal,
            '<', \$input,
            '>', \$out,
        );
        1;
    };
    ok( $ok, 'run() with close_terminal + stdin redirect succeeds' );
    like( $out, qr/got:ping/, 'child reads stdin correctly after close_terminal' );
}

##
## Test 6-7: close_terminal works with async API (start/pump/finish)
##
{
    my $out = '';
    my $h = start(
        [ $^X, '-e', 'print "async ok\n"' ],
        init => \&close_terminal,
        '>', \$out,
    );
    pump $h while $h->pumpable;
    my $ok = eval { finish $h; 1 };
    ok( $ok, 'start/pump/finish with close_terminal succeeds' )
        or diag "error: $@";
    like( $out, qr/async ok/, 'async child output captured after close_terminal' );
}

##
## Test 8: child SID matches its own PID (setsid makes the caller the session leader)
##
{
    my $out = '';
    run(
        [ $^X, '-MPOSIX', '-e', 'print "$$:", POSIX::getsid(0), "\n"' ],
        init => \&close_terminal,
        '>', \$out,
    );
    chomp $out;
    my ( $pid, $sid ) = split /:/, $out;
    is( $sid, $pid, 'child SID equals its PID (session leader via setsid)' );
}

##
## Test 9-10: close_terminal with stderr redirect
##
{
    my $out = '';
    my $err = '';
    my $ok = eval {
        run(
            [ $^X, '-e', 'print STDOUT "out\n"; print STDERR "err\n"' ],
            init => \&close_terminal,
            '>',  \$out,
            '2>', \$err,
        );
        1;
    };
    ok( $ok, 'run() with close_terminal + stdout + stderr succeeds' );
    like( $out, qr/out/, 'stdout captured after close_terminal with separate stderr' );
}
