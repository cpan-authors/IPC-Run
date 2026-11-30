#!/usr/bin/perl

=pod

=head1 NAME

win32_stdio_inherit.t - child must inherit stdio when no I/O redirects specified

=head1 DESCRIPTION

Regression test for https://github.com/cpan-authors/IPC-Run/issues/299

When no I/O redirections are specified, the child should inherit the
parent's stdin, stdout and stderr.  The GH#141 fix marked all handles as
non-inheritable, but originally omitted the standard I/O handles from the
safe list when no operations referenced them, causing the child to lose
access to the terminal.

=cut

use strict;
use warnings;

use Test::More;
use File::Temp ();
use IPC::Run qw(run start finish);

plan skip_all => 'Win32 only' unless $^O eq 'MSWin32';
plan tests => 2;

my $probe = File::Temp->new( SUFFIX => '.txt', UNLINK => 1 );
my $probe_path = "$probe";
close $probe;

# --- Test 1: run() without I/O captures --------------------------------
#
# Redirect our own STDOUT to a temp file so the child's inherited fd 1
# writes there.  After the child exits, check the file.

{
    my $tmpfile = File::Temp->new( SUFFIX => '.txt', UNLINK => 1 );
    my $tmpname = "$tmpfile";
    close $tmpfile;

    open my $saved, '>&', \*STDOUT or die "dup STDOUT: $!";
    open STDOUT, '>', $tmpname or die "redirect STDOUT: $!";

    run( [ $^X, '-e', "print qq{gh299_probe\n}" ] );

    close STDOUT;
    open STDOUT, '>&', $saved or die "restore STDOUT: $!";
    close $saved;

    my $got = do {
        open my $fh, '<', $tmpname or die "open $tmpname: $!";
        local $/;
        <$fh>;
    };

    like( $got, qr/gh299_probe/, 'run() without captures: child output reaches inherited stdout' );
}

# --- Test 2: start()/pump()/finish() without I/O captures ---------------

{
    my $tmpfile = File::Temp->new( SUFFIX => '.txt', UNLINK => 1 );
    my $tmpname = "$tmpfile";
    close $tmpfile;

    open my $saved, '>&', \*STDOUT or die "dup STDOUT: $!";
    open STDOUT, '>', $tmpname or die "redirect STDOUT: $!";

    my $h = start( [ $^X, '-e', "print qq{gh299_async\n}" ] );
    while ( $h->pumpable ) { $h->pump }
    $h->finish;

    close STDOUT;
    open STDOUT, '>&', $saved or die "restore STDOUT: $!";
    close $saved;

    my $got = do {
        open my $fh, '<', $tmpname or die "open $tmpname: $!";
        local $/;
        <$fh>;
    };

    like( $got, qr/gh299_async/, 'start/pump/finish without captures: child output reaches inherited stdout' );
}
