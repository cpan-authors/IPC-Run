#!/usr/bin/perl

=pod

=head1 NAME

signal.t - Test suite IPC::Run->signal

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

use Test::More;
use IPC::Run qw( start pump finish timeout );

BEGIN {
    if ( IPC::Run::Win32_MODE() ) {
        plan skip_all => 'Skipping on Win32';
        exit(0);
    }
    else {
        plan tests => 4;
    }
}

my @receiver = (
    $^X,
    '-e',
    <<'END_RECEIVER',
      my $which = "IDLE";
      $SIG{USR1} = sub { $which = "USR1" };
      $SIG{USR2} = sub { $which = "USR2" };
      $| = 1;
      print "ready\n";
      for (1..30) { sleep 1; print "$which\n" }
END_RECEIVER
);

my $h;
my $out;

$h = start \@receiver, \undef, \$out, timeout(30);
pump $h until $out =~ /ready/;
ok( 1, 'child started and printed ready marker' );
$out = '';

my @send = qw( USR2 USR1 USR2 USR1 );
my %sent;
for my $sig (@send) {
    $h->signal($sig);
    $sent{$sig}++;
    pump $h until ( () = $out =~ /\b$sig\b/g ) >= $sent{$sig};
}

my @got = grep { /^USR[12]$/ } split /\n/, $out;
is( scalar @got, 4, 'received exactly 4 signal-triggered lines' );
is_deeply( \@got, \@send, 'signals delivered in correct order' );

$h->signal("TERM");
finish $h;
ok( 1, 'child terminated cleanly' );
