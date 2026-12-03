#!/usr/bin/perl

=pod

=head1 NAME

pipe_operator.t - Test suite for <pipe, >pipe, <blocking_pipe, &>pipe operators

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
use IPC::Run qw( start run harness );
use IPC::Run::Debug qw( _map_fds );

my @perl = ($^X);
my $nl   = $^O eq 'MSWin32' ? "\r\n" : "\n";

plan tests => 37;

my $fd_map = _map_fds;

## =================================================================
## >pipe with GLOB: stdout to caller-readable pipe
## =================================================================
{
    my $h = start [ @perl, '-e', 'print "hello\n"' ], '>pipe', \*POUT1;
    my $line = <POUT1>;
    close POUT1;
    $h->finish;
    is( $line, "hello$nl", '>pipe GLOB: correct output' );
    is( _map_fds, $fd_map, '>pipe GLOB: no fd leak' );
}

## =================================================================
## >pipe with scalar ref: stdout to caller-readable pipe
## =================================================================
{
    my $fh;
    my $h = start [ @perl, '-e', 'print "world\n"' ], '>pipe', \$fh;
    ok( defined fileno($fh), '>pipe \\$fh: filehandle is valid' );
    my $line = <$fh>;
    close $fh;
    $h->finish;
    is( $line, "world$nl", '>pipe \\$fh: correct output' );
    is( _map_fds, $fd_map, '>pipe \\$fh: no fd leak' );
}

## =================================================================
## 2>pipe: stderr to caller-readable pipe, stdout to scalar
## =================================================================
{
    my $out = '';
    my $h = start [ @perl, '-e', 'print "out\n"; print STDERR "err\n"' ],
        '>', \$out, '2>pipe', \*PERR1;
    my $err_line = <PERR1>;
    close PERR1;
    $h->finish;
    is( $out,      "out$nl",  '2>pipe GLOB: stdout captured in scalar' );
    is( $err_line, "err$nl",  '2>pipe GLOB: stderr through pipe' );
    is( _map_fds,  $fd_map,   '2>pipe GLOB: no fd leak' );
}

## =================================================================
## &>pipe: combined stdout+stderr to one pipe (& before >pipe)
## =================================================================
{
    my $h = start [ @perl, '-e', 'print "O"; print STDERR "E"' ],
        '&>pipe', \*PBOTH1;
    my $data = '';
    while ( read PBOTH1, my $buf, 4096 ) {
        $data .= $buf;
    }
    close PBOTH1;
    $h->finish;
    ## Both O and E must appear, but order depends on buffering
    like( $data, qr/O/, '&>pipe GLOB: contains stdout' );
    like( $data, qr/E/, '&>pipe GLOB: contains stderr' );
    is( length($data), 2, '&>pipe GLOB: exactly 2 bytes' );
    is( _map_fds, $fd_map, '&>pipe GLOB: no fd leak' );
}

## =================================================================
## >pipe&: same as &>pipe, alternate syntax
## =================================================================
{
    my $fh;
    my $h = start [ @perl, '-e', 'print "X"; print STDERR "Y"' ],
        '>pipe&', \$fh;
    my $data = '';
    while ( read $fh, my $buf, 4096 ) {
        $data .= $buf;
    }
    close $fh;
    $h->finish;
    like( $data, qr/X/, '>pipe& \\$fh: contains stdout' );
    like( $data, qr/Y/, '>pipe& \\$fh: contains stderr' );
    is( length($data), 2, '>pipe& \\$fh: exactly 2 bytes' );
    is( _map_fds, $fd_map, '>pipe& \\$fh: no fd leak' );
}

## =================================================================
## <pipe with GLOB: caller writes to child stdin
## =================================================================
{
    my $out = '';
    my $h = start [ @perl, '-pe', '1' ], '<pipe', \*PIN1, '>', \$out;
    print {*PIN1} "typed\n";
    close PIN1;
    $h->finish;
    is( $out, "typed$nl", '<pipe GLOB: data flows through' );
    is( _map_fds, $fd_map, '<pipe GLOB: no fd leak' );
}

## =================================================================
## <pipe with scalar ref: caller writes to child stdin
## =================================================================
{
    my $in_fh;
    my $out = '';
    my $h = start [ @perl, '-pe', '1' ], '<pipe', \$in_fh, '>', \$out;
    ok( defined fileno($in_fh), '<pipe \\$fh: filehandle is valid' );
    print {$in_fh} "line\n";
    close $in_fh;
    $h->finish;
    is( $out, "line$nl", '<pipe \\$fh: data flows through' );
    is( _map_fds, $fd_map, '<pipe \\$fh: no fd leak' );
}

## =================================================================
## <blocking_pipe with scalar ref
## =================================================================
SKIP: {
    skip "Win32 pipes are always blocking", 3 if IPC::Run::Win32_MODE();

    my $in_fh;
    my $out = '';
    my $h = start [ @perl, '-pe', '1' ], '<blocking_pipe', \$in_fh, '>', \$out;
    ok( defined fileno($in_fh), '<blocking_pipe \\$fh: filehandle is valid' );
    print {$in_fh} "blocking\n";
    close $in_fh;
    $h->finish;
    is( $out, "blocking$nl", '<blocking_pipe \\$fh: data flows through' );
    is( _map_fds, $fd_map, '<blocking_pipe \\$fh: no fd leak' );
}

## =================================================================
## Simultaneous <pipe and >pipe: full duplex via pipes
## =================================================================
{
    my $out = '';
    my $h = start [ @perl, '-pe', '$_ = uc' ],
        '<pipe', \*DIN, '>pipe', \*DOUT;
    print {*DIN} "lower\n";
    close DIN;
    my $line = <DOUT>;
    close DOUT;
    $h->finish;
    is( $line, "LOWER$nl", 'duplex <pipe + >pipe: transforms correctly' );
    is( _map_fds, $fd_map, 'duplex: no fd leak' );
}

## =================================================================
## >pipe with run(): works for small output (no deadlock)
## =================================================================
{
    my $r = run [ @perl, '-e', 'print "small\n"' ], '>pipe', \*ROUT;
    ok( $r, '>pipe with run(): succeeds' );
    my $line = <ROUT>;
    close ROUT;
    is( $line, "small$nl", '>pipe with run(): correct output' );
    is( _map_fds, $fd_map, '>pipe with run(): no fd leak' );
}

## =================================================================
## >pipe + 2>pipe with run(): separate pipes for stdout and stderr
## =================================================================
{
    my $r = run [ @perl, '-e', 'print "so\n"; print STDERR "se\n"' ],
        '>pipe', \*SPOUT, '2>pipe', \*SPERR;
    ok( $r, '>pipe + 2>pipe with run(): succeeds' );
    my $out_line = <SPOUT>;
    my $err_line = <SPERR>;
    close SPOUT;
    close SPERR;
    is( $out_line, "so$nl", 'separate pipes run(): stdout correct' );
    is( $err_line, "se$nl", 'separate pipes run(): stderr correct' );
    is( _map_fds,  $fd_map, 'separate pipes run(): no fd leak' );
}

## =================================================================
## &>pipe with run(): combined stdout+stderr
## =================================================================
{
    my $r = run [ @perl, '-e', '$| = 1; print "A"; print STDERR "B"' ],
        '&>pipe', \*RPBOTH;
    ok( $r, '&>pipe with run(): succeeds' );
    my $data = '';
    while ( read RPBOTH, my $buf, 4096 ) {
        $data .= $buf;
    }
    close RPBOTH;
    like( $data, qr/A/, '&>pipe with run(): contains stdout' );
    like( $data, qr/B/, '&>pipe with run(): contains stderr' );
    is( _map_fds, $fd_map, '&>pipe with run(): no fd leak' );
}
