#!/usr/bin/perl

=pod

=head1 NAME

pty_sibling_fds.t - Verify pty slave fds don't leak into non-pty pipeline siblings

=head1 DESCRIPTION

When a pipeline mixes pty and non-pty children, the non-pty child should not
inherit pty slave file descriptors from its siblings.  A leaked slave fd
delays EOF on the pty master until the sibling exits, and wastes resources
in exec'd processes that never use the pty.

=cut

use strict;
use warnings;

BEGIN {
    $| = 1;
    $^W = 1;
}

use Test::More;

BEGIN {
    if ( !eval { require IO::Pty; } ) {
        plan skip_all => "IO::Pty not installed";
    }
    elsif ( !eval { IO::Pty->VERSION('1.25'); 1 } ) {
        plan skip_all => "IO::Pty >= 1.25 required";
    }
    elsif ( $^O =~ /(?:dragonfly|aix|freebsd|openbsd|netbsd|darwin)/ ) {
        plan skip_all => "$^O may deadlock on pty+pipeline tests";
    }
    elsif ( $^O =~ /Win32/i ) {
        plan skip_all => "No pty support on Win32";
    }
    else {
        plan tests => 4;
    }
}

use IPC::Run qw( run );
use IPC::Run::Debug qw( _map_fds );

# Pre-open an IO::Pty to warm up libc caches (e.g. /var/run/dev.db
# on OpenBSD, /var/lib/sss/mc/group on Linux with sssd) so stale
# library fds don't confuse the comparison.
{ my $pty = IO::Pty->new }

sub count_high_fds {
    my ($map) = @_;
    my $count = 0;
    for my $i ( 3 .. length($map) - 1 ) {
        $count++ if substr( $map, $i, 1 ) =~ /\d/;
    }
    return $count;
}

# --- Baseline: CODE ref in a plain pipeline (no pty anywhere) ---

my $baseline_map = '';
my $in_base = "hello\n";
my $out_base;

run(
    [ $^X, '-e', 'print "hello\n"' ],
    '<', \$in_base,
    '|',
    sub { $baseline_map = _map_fds(); },
    '>', \$out_base,
);

my $baseline_high = count_high_fds($baseline_map);
diag("Baseline fd map: $baseline_map  (high fds: $baseline_high)");
ok( length($baseline_map) > 0, "baseline child reported fd map" );

# --- Pty case: CODE ref sibling of a child with pty stdin ---

my $pty_map = '';
my $pty_in = "hello\n";
my $out_pty;

run(
    [ $^X, '-e', 'print "hello\n"' ],
    '<pty<', \$pty_in,
    '|',
    sub { $pty_map = _map_fds(); },
    '>', \$out_pty,
);

my $pty_high = count_high_fds($pty_map);
diag("Pty sibling fd map: $pty_map  (high fds: $pty_high)");
ok( length($pty_map) > 0, "pty sibling child reported fd map" );

# The pty sibling should have at most 1 extra fd compared to baseline
# (the pty block legitimately adds close_terminal overhead, but should
# NOT leak the pty slave fd).  Before the fix, an extra pty slave fd
# would appear here.
my $extra = $pty_high - $baseline_high;
diag("Extra fds in pty sibling vs baseline: $extra");
cmp_ok( $extra, '<=', 1,
    "non-pty child does not leak pty slave fds from sibling ($extra extra)" );

# Sanity: pipeline output worked
like( $out_pty, qr/hello/, "pipeline with pty sibling produced output" );
