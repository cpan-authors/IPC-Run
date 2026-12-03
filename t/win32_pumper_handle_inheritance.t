#!/usr/bin/perl

=pod

=head1 NAME

win32_pumper_handle_inheritance.t - pumpers must not inherit caller-owned handles

=head1 DESCRIPTION

Companion test for t/win32_no_tempdir_handle_inheritance.t.

The GH#141 fix marks non-child handles as non-inheritable before
CreateProcess in C<win32_spawn>.  However, redirected I/O on Win32 uses
I<pumper> helper processes (see L<IPC::Run::Win32IO>), and those
are spawned via a separate code path that did not apply the same
protection.  Pumper processes therefore inherited every inheritable
handle open in the parent at spawn time, keeping resources (e.g.
File::Temp directories) locked for the pumper's entire lifetime.

This test verifies that the pumper code path also excludes caller-owned
handles from inheritance.

=cut

use strict;
use warnings;

use Test::More;
use File::Temp;
use IPC::Run qw(start pump finish);

plan skip_all => 'Win32 only' unless $^O eq 'MSWin32';
plan tests => 1;

my $dir_path;
{
    my $tempdir = File::Temp->newdir;
    $dir_path = "$tempdir";

    my $file = "$tempdir/probe.txt";
    open my $fh, '>', $file or die "open: $!";
    print {$fh} "test\n";
    close $fh;

    # Use I/O redirections so pumper helper processes are spawned.
    my ( $in, $out, $err ) = ( '', '', '' );
    my $h = start(
        [ $ENV{COMSPEC} || 'cmd.exe', '/c', 'echo pumper_probe' ],
        \$in, \$out, \$err,
    );

    while ( $h->pumpable ) { $h->pump }
    finish $h;

    # $tempdir goes out of scope here.  Before the fix, pumper processes
    # inherited the File::Temp directory handle, keeping it locked even
    # after the main child exited.
}

ok( !-d $dir_path,
    'File::Temp tempdir cleaned up — pumper did not inherit dir handle' );
