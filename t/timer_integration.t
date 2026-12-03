#!/usr/bin/perl

=pod

=head1 NAME

timer_integration.t - Integration tests for timers/timeouts with async harness API

=head1 DESCRIPTION

Tests timer and timeout behavior in real harnesses using start()/pump()/finish().
The existing timer.t tests the Timer object state machine in isolation;
timeout.t tests basic pump-until-timeout. This file covers integration gaps:
multiple timers, pump_nb interaction, timer reset mid-harness, zero-interval
timeout, exception content, timer state after finish(), and timers with
active I/O.

=cut

use strict;
use warnings;

BEGIN {
    $| = 1;
    $^W = 1;
}

use Test::More;
use IPC::Run qw( start harness pump finish timer timeout );

plan tests => 40;

my @cat = ( $^X, '-pe', 'BEGIN { $| = 1 }' );

## ===================================================================
## 1. Timeout exception message matches documented pattern
## ===================================================================

{
    my $t = timeout( 1 );
    my $h = start( [ $^X, '-e', 'sleep 60' ], \( my $in = '' ), \( my $out ), $t );
    eval { pump $h };
    like( $@, qr/^IPC::Run: timeout on timer #\d+/, 'timeout exception matches documented pattern' );
    ok( $t->is_expired, 'timeout is expired after exception' );
    $h->kill_kill;
}

## ===================================================================
## 2. Custom exception string is thrown verbatim
## ===================================================================

{
    my $t = timeout( 1, exception => 'custom boom' );
    my $h = start( [ $^X, '-e', 'sleep 60' ], \( my $in = '' ), \( my $out ), $t );
    eval { pump $h };
    like( $@, qr/custom boom/, 'custom exception string is thrown' );
    $h->kill_kill;
}

## ===================================================================
## 3. Non-fatal timer expires without throwing
## ===================================================================

{
    my $t = timer( 1 );
    my $h = start( [ $^X, '-e', 'sleep 60' ], \( my $in = '' ), \( my $out ), $t );
    pump $h until $t->is_expired;
    ok( $t->is_expired, 'non-fatal timer expires' );
    ok( !$t->is_running, 'non-fatal timer stops running on expiry' );
    $h->kill_kill;
}

## ===================================================================
## 4. Multiple timers on one harness — shorter one fires first
## ===================================================================

{
    my $t_short = timeout( 1, exception => 'short timer' );
    my $t_long  = timer( 60 );
    my $h = start(
        [ $^X, '-e', 'sleep 120' ],
        \( my $in = '' ), \( my $out ),
        $t_short, $t_long,
    );
    eval { pump $h };
    like( $@, qr/short timer/, 'shorter timeout fires first with multiple timers' );
    ok( $t_short->is_expired, 'short timer is expired' );
    ok( $t_long->is_running,  'long timer is still running' );
    $h->kill_kill;
}

## ===================================================================
## 5. Multiple non-fatal timers — both eventually expire
## ===================================================================

{
    my $t1 = timer( 1 );
    my $t2 = timer( 2 );
    my $h = start(
        [ $^X, '-e', 'sleep 60' ],
        \( my $in = '' ), \( my $out ),
        $t1, $t2,
    );

    pump $h until $t1->is_expired;
    ok( $t1->is_expired,  'first non-fatal timer expired' );
    ok( $t2->is_running,  'second non-fatal timer still running' );

    pump $h until $t2->is_expired;
    ok( $t2->is_expired,  'second non-fatal timer expired' );
    $h->kill_kill;
}

## ===================================================================
## 6. pump_nb checks timers (timeout fires even in non-blocking mode)
## ===================================================================

{
    my $t = timeout( 1, exception => 'pump_nb timeout' );
    my $h = start( [ $^X, '-e', 'sleep 60' ], \( my $in = '' ), \( my $out ), $t );

    my $fired = 0;
    my $start = time;
    while ( time - $start < 10 ) {
        eval { $h->pump_nb };
        if ( $@ && $@ =~ /pump_nb timeout/ ) {
            $fired = 1;
            last;
        }
        select( undef, undef, undef, 0.1 );
    }
    ok( $fired, 'timeout fires via pump_nb' );
    ok( $t->is_expired, 'timer is expired after pump_nb timeout' );
    $h->kill_kill;
}

## ===================================================================
## 7. Non-fatal timer with pump_nb
## ===================================================================

{
    my $t = timer( 1 );
    my $h = start( [ $^X, '-e', 'sleep 60' ], \( my $in = '' ), \( my $out ), $t );

    my $start = time;
    while ( time - $start < 10 ) {
        $h->pump_nb;
        last if $t->is_expired;
        select( undef, undef, undef, 0.1 );
    }
    ok( $t->is_expired, 'non-fatal timer expires with pump_nb' );
    $h->kill_kill;
}

## ===================================================================
## 8. Zero-interval timeout fires on first pump
## ===================================================================

{
    my $t = timeout( 0, exception => 'zero timeout' );
    my $h = start( [ $^X, '-e', 'sleep 60' ], \( my $in = '' ), \( my $out ), $t );
    eval { pump $h };
    like( $@, qr/zero timeout/, 'zero-interval timeout fires on first pump' );
    ok( $t->is_expired, 'zero-interval timer is expired' );
    $h->kill_kill;
}

## ===================================================================
## 9. Timer interval change mid-harness (documented pattern)
## ===================================================================
## From the POD:
##   pump $h until $out =~ /prompt/;
##   $t->interval( 5 );
##   pump $h until $out =~ /expected response/;

{
    my $t = timer( 60 );
    my $h = start( [ $^X, '-e', 'sleep 120' ], \( my $in = '' ), \( my $out ), $t );

    ok( $t->is_running, 'timer running after start' );
    my $old_end = $t->end_time;

    # Change interval to something short
    $t->interval( 1 );
    my $new_end = $t->end_time;
    ok( $new_end < $old_end, 'interval change mid-harness recalculates end_time' );

    pump $h until $t->is_expired;
    ok( $t->is_expired, 'timer expires with new shorter interval' );
    $h->kill_kill;
}

## ===================================================================
## 10. Timer reset mid-harness stops it from expiring
## ===================================================================

{
    my $t = timer( 1 );
    my $h = start( [ $^X, '-e', 'sleep 60' ], \( my $in = '' ), \( my $out ), $t );

    ok( $t->is_running, 'timer running before reset' );
    $t->reset;
    ok( $t->is_reset, 'timer is reset after reset()' );

    # Pump for a bit — the timer should NOT expire (it's reset, not running)
    my $start = time;
    my $expired = 0;
    while ( time - $start < 3 ) {
        $h->pump_nb;
        if ( $t->is_expired ) {
            $expired = 1;
            last;
        }
        select( undef, undef, undef, 0.1 );
    }
    ok( !$expired, 'reset timer does not expire during pump' );
    ok( $t->is_reset, 'timer remains reset' );
    $h->kill_kill;
}

## ===================================================================
## 11. Timer restart after expiry (documented in Timer POD)
## ===================================================================

{
    my $t = timer( 1 );
    my $h = start( [ $^X, '-e', 'sleep 60' ], \( my $in = '' ), \( my $out ), $t );

    pump $h until $t->is_expired;
    ok( $t->is_expired, 'timer expired first time' );

    # Restart with a new interval
    $t->start( 1 );
    ok( $t->is_running, 'timer is running after restart from expired state' );

    pump $h until $t->is_expired;
    ok( $t->is_expired, 'timer expired second time after restart' );
    $h->kill_kill;
}

## ===================================================================
## 12. Timer state after finish() on fast-exiting child
## ===================================================================

{
    my $t = timer( 60 );
    my $h = start( [ $^X, '-e', 'exit 0' ], \( my $in = '' ), \( my $out ), $t );
    finish $h;
    # Timer was running during the harness, but finish() doesn't expire it.
    # It should still be running (finish drains, but doesn't reset timers).
    ok( $t->is_running, 'timer still running after finish() of fast child' );
    ok( !$t->is_expired, 'timer not expired after finish()' );
}

## ===================================================================
## 13. Timeout with finish() — child exits before timeout
## ===================================================================

{
    my $t = timeout( 60 );
    my $h = start( [ $^X, '-e', 'exit 0' ], \( my $in = '' ), \( my $out ), $t );
    eval { finish $h };
    is( $@, '', 'timeout does not fire when child exits quickly' );
    ok( $t->is_running, 'timeout still running after clean finish' );
}

## ===================================================================
## 14. Timer with active I/O — child writes output within timeout window
## ===================================================================

{
    my $out = '';
    my $t = timeout( 10 );
    my $h = start(
        [ $^X, '-e', 'print "hello\n"; exit 0' ],
        \( my $in = '' ), \$out,
        $t,
    );
    eval { finish $h };
    is( $@, '', 'no timeout with active I/O and fast child' );
    like( $out, qr/hello/, 'output captured with timer present' );
}

## ===================================================================
## 15. Timer with active I/O — pump loop collects output before timeout
## ===================================================================

{
    my $out = '';
    my $t = timeout( 10 );
    my $h = start(
        [ $^X, '-e', 'for (1..5) { print "line $_\n" } exit 0' ],
        \( my $in = '' ), \$out,
        $t,
    );

    eval {
        pump $h until ! $h->pumpable;
    };
    is( $@, '', 'no exception during I/O-active pump loop' );
    my @lines = grep { /^line \d+$/ } split /\n/, $out;
    is( scalar @lines, 5, 'all 5 lines captured with timer present' );
}

## ===================================================================
## 16. Timer name appears in timeout exception
## ===================================================================

{
    my $t = timeout( 1, name => 'my_watchdog' );
    my $h = start( [ $^X, '-e', 'sleep 60' ], \( my $in = '' ), \( my $out ), $t );
    eval { pump $h };
    like( $@, qr/my_watchdog/, 'timer name appears in exception message' );
    $h->kill_kill;
}

## ===================================================================
## 17. Timeout exception is a die-able string (re-throwable)
## ===================================================================

{
    my $t = timeout( 1 );
    my $h = start( [ $^X, '-e', 'sleep 60' ], \( my $in = '' ), \( my $out ), $t );
    eval { pump $h };
    my $err = $@;
    ok( defined $err && length($err), 'exception is a non-empty string' );
    eval { die $err };
    like( $@, qr/IPC::Run: timeout/, 'exception is re-throwable' );
    $h->kill_kill;
}

## ===================================================================
## 18. Harness with timeout works via run() shorthand (finish-to-finish)
## ===================================================================

{
    my $out;
    eval {
        IPC::Run::run(
            [ $^X, '-e', 'print "fast\n"' ],
            \( my $in = '' ), \$out,
            timeout( 10 ),
        );
    };
    is( $@, '', 'run() with timeout succeeds for fast child' );
    like( $out, qr/fast/, 'run() with timeout captures output' );
}

## ===================================================================
## 19. run() with timeout that fires
## ===================================================================

{
    eval {
        IPC::Run::run(
            [ $^X, '-e', 'sleep 60' ],
            \( my $in = '' ), \( my $out ),
            timeout( 1, exception => 'run timeout' ),
        );
    };
    like( $@, qr/run timeout/, 'run() fires timeout on slow child' );
}
