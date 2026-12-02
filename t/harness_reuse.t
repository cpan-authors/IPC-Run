#!/usr/bin/perl

=pod

=head1 NAME

harness_reuse.t - Verify data flow correctness when a harness is reused

=head1 DESCRIPTION

IPC::Run allows calling start()/finish() multiple times on the same
harness object.  t/started.t tests the state flag; this file tests
that actual I/O data and exit codes are correct across runs.

=cut

use strict;
use warnings;

BEGIN {
    $|  = 1;
    $^W = 1;
    if ( $ENV{PERL_CORE} ) {
        chdir '../lib/IPC/Run' if -d '../lib/IPC/Run';
        unshift @INC, 'lib', '../..';
        $^X = '../../../t/' . $^X;
    }
}

use Test::More tests => 13;
use IPC::Run qw( harness start pump finish );

my @perl = ($^X);

# --- Test group 1: stdout isolation across runs ---
# Output from run 1 must not leak into run 2.
{
    my $out = '';
    my $h = harness [ @perl, '-e', 'print "run1"' ], '>', \$out;

    $h->start;
    $h->finish;
    is( $out, 'run1', 'first run captures correct stdout' );

    $out = '';
    $h->start;
    $h->finish;
    is( $out, 'run1', 'second run of same command produces same output' );
}

# --- Test group 2: stdin/stdout round-trip on reuse ---
{
    my $in  = "alpha\n";
    my $out = '';
    my @cat = ( @perl, '-e', 'print while <STDIN>' );
    my $h = harness \@cat, '<', \$in, '>', \$out;

    $h->start;
    $h->finish;
    is( $out, "alpha\n", 'first run echoes input correctly' );

    $in  = "beta\n";
    $out = '';
    $h->start;
    $h->finish;
    is( $out, "beta\n", 'second run echoes NEW input, not stale data' );

    $in  = "gamma\n";
    $out = '';
    $h->start;
    $h->finish;
    is( $out, "gamma\n", 'third run still works' );
}

# --- Test group 3: exit code isolation ---
{
    my $out = '';
    my @cmd = ( @perl, '-e', 'print "ok"; exit 0' );
    my $h = harness \@cmd, '>', \$out;

    $h->start;
    my $r1 = $h->finish;
    ok( $r1, 'first run (exit 0) succeeds' );
    ok( !$h->result, 'result() is false after exit 0' );

    my $out2 = '';
    my @fail = ( @perl, '-e', 'exit 42' );
    my $h2 = harness \@fail, '>', \$out2;

    $h2->start;
    my $r2 = $h2->finish;
    ok( !$r2, 'failing run reports failure' );
    is( $h2->result, 42, 'result() reflects the exit code of the last run' );
}

# --- Test group 4: stderr isolation on reuse ---
{
    my $out = '';
    my $err = '';
    my @cmd = ( @perl, '-e', 'print STDOUT "out1"; print STDERR "err1"' );
    my $h = harness \@cmd, '>', \$out, '2>', \$err;

    $h->start;
    $h->finish;
    is( $out, 'out1', 'first run stdout correct' );
    is( $err, 'err1', 'first run stderr correct' );

    $out = '';
    $err = '';
    $h->start;
    $h->finish;
    is( $out, 'out1', 'reused harness stdout still correct' );
    is( $err, 'err1', 'reused harness stderr still correct' );
}
