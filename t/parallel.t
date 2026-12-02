#!/usr/bin/perl

=pod

=head1 NAME

parallel.t - Test suite for running multiple processes in parallel.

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

## Handy to have when our output is intermingled with debugging output sent
## to the debugging fd.
select STDERR;
select STDOUT;

BEGIN {
    use Test::More;
    if ( $^O eq 'MSWin32' ) {
        plan skip_all => 'Parallel tests are dangerous on MSWin32';
    }
    else {
        plan tests => 14;
    }

}
use IPC::Run qw( start pump finish );

my @perl = ($^X);
my @catter = ( @perl, '-pe1' );

## IPC::Run drains input scalars after sending, so save expected values.
my $exp1 = "Hello world 1\n";
my $exp2 = "Hello world 2\n";
my $text1 = $exp1;
my $text2 = $exp2;

my ( $h1,   $h2 );
my ( $out1, $out2 );
$h1 = start \@catter, "<", \$text1, ">", \$out1;
ok($h1, 'start harness 1');
$h2 = start \@catter, "<", \$text2, ">", \$out2;
ok($h2, 'start harness 2');
pump $h1;
ok(1, 'pump harness 1 did not die');
pump $h2;
ok(1, 'pump harness 2 did not die');
finish $h1;
ok(1, 'finish harness 1 did not die');
finish $h2;
ok(1, 'finish harness 2 did not die');
is($out1, $exp1, 'harness 1 output correct');
is($out2, $exp2, 'harness 2 output correct');

## Verify data isolation: distinct input produces distinct output,
## ruling out fd leaks or shared-state corruption between harnesses.
{
    my $exp_a = "aaa\n" x 50;
    my $exp_b = "bbb\n" x 50;
    my $in_a = $exp_a;
    my $in_b = $exp_b;
    my ($out_a, $out_b) = ('', '');

    my $ha = start \@catter, '<', \$in_a, '>', \$out_a;
    my $hb = start \@catter, '<', \$in_b, '>', \$out_b;
    ok($ha && $hb, 'both isolation harnesses started');

    finish $ha;
    finish $hb;
    is($out_a, $exp_a, 'isolation: harness A output matches its own input');
    is($out_b, $exp_b, 'isolation: harness B output matches its own input');

    unlike($out_a, qr/bbb/, 'isolation: harness A has no data from B');
    unlike($out_b, qr/aaa/, 'isolation: harness B has no data from A');
    isnt($out_a, $out_b, 'isolation: outputs are distinct');
}
