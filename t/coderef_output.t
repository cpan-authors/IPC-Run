#!/usr/bin/perl

=pod

=head1 NAME

coderef_output.t - Verify CODE ref children flush buffered output

=head1 DESCRIPTION

CODE ref children run in a forked process that exits via POSIX::_exit().
Since _exit() does not flush PerlIO buffers, any print() output still
buffered at exit would be silently lost.  This test verifies the fix.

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
use IPC::Run qw( run );

if ( IPC::Run::Win32_MODE() ) {
    plan skip_all => "CODE ref children not supported on Win32";
}

plan tests => 5;

{
    my $out = '';
    run sub { print "hello\n" }, '>', \$out;
    is( $out, "hello\n", 'buffered print() captured from CODE ref child' );
}

{
    my $out = '';
    run sub { $| = 1; print "flushed\n" }, '>', \$out;
    is( $out, "flushed\n", 'autoflush print() still works (no regression)' );
}

{
    my $out = '';
    my $data = 'X' x 10_000;
    run sub { print $data }, '>', \$out;
    is( length $out, 10_000, 'large buffered output fully captured' );
}

{
    my $out = '';
    eval {
        run sub { print "partial"; die "deliberate\n" }, '>', \$out;
    };
    is( $out, 'partial', 'output captured even when CODE ref dies' );
    like( $@, qr/deliberate/, 'exception still propagated' );
}
