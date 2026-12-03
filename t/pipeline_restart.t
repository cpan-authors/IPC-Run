use strict;

BEGIN {
    $^W = 1;
}

use Test::More;

BEGIN {
    if ( $^O eq 'MSWin32' ) {
        plan skip_all => 'Pipelines not supported on Win32';
    }
    else {
        plan tests => 14;
    }
}

use IPC::Run qw( harness );
use IPC::Run::Debug qw( _map_fds );

my @perl = ($^X);

## Restarting a pipeline harness must not leak file descriptors.
## Before the fix, each restart leaked 2 fds per pipe stage because
## _open_pipes processed shared output ops twice (once from the
## sharing loop's copy in a non-last kid, once from the originating
## kid), creating a pipe pair whose fds were then overwritten.

{
    my $out = '';
    my $h = harness(
        [ @perl, '-e', 'print qq{hello\n}' ],
        '|',
        [ @perl, '-pe', '1' ],
        '>', \$out,
    );

    my $fd_map = _map_fds();

    $h->run;
    is( $out, "hello\n", 'pipeline run 1 output correct' );
    is( _map_fds(), $fd_map, 'no fd leak after pipeline run 1' );

    $out = '';
    $h->run;
    is( $out, "hello\n", 'pipeline run 2 output correct' );
    is( _map_fds(), $fd_map, 'no fd leak after pipeline run 2' );

    $out = '';
    $h->run;
    is( $out, "hello\n", 'pipeline run 3 output correct' );
    is( _map_fds(), $fd_map, 'no fd leak after pipeline run 3' );
}

## 3-stage pipeline restart
{
    my $out = '';
    my $h = harness(
        [ @perl, '-e', 'print qq{abc\n}' ],
        '|',
        [ @perl, '-pe', 'tr/a-z/A-Z/' ],
        '|',
        [ @perl, '-pe', '1' ],
        '>', \$out,
    );

    my $fd_map = _map_fds();

    $h->run;
    is( $out, "ABC\n", '3-stage pipeline run 1 output correct' );
    is( _map_fds(), $fd_map, 'no fd leak after 3-stage run 1' );

    $out = '';
    $h->run;
    is( $out, "ABC\n", '3-stage pipeline run 2 output correct' );
    is( _map_fds(), $fd_map, 'no fd leak after 3-stage run 2' );
}

## Pipeline with stderr capture on restart
{
    my ( $out, $err ) = ( '', '' );
    my $h = harness(
        [ @perl, '-e', 'print STDOUT qq{out\n}; print STDERR qq{err\n}' ],
        '|',
        [ @perl, '-pe', '1' ],
        '>', \$out, '2>', \$err,
    );

    my $fd_map = _map_fds();

    $h->run;
    is( $out, "out\n", 'pipeline+stderr run 1 stdout correct' );

    $out = '';
    $err = '';
    $h->run;
    is( $out, "out\n", 'pipeline+stderr run 2 stdout correct' );
    is( _map_fds(), $fd_map, 'no fd leak after pipeline+stderr run 2' );
}

## start/finish restart (async API)
{
    my $out = '';
    my $h = harness(
        [ @perl, '-e', 'print qq{async\n}' ],
        '|',
        [ @perl, '-pe', '1' ],
        '>', \$out,
    );

    $h->start;
    $h->finish;
    is( $out, "async\n", 'start/finish pipeline restart output correct' );
}
