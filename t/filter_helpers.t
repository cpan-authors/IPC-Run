#!/usr/bin/perl

=pod

=head1 NAME

filter_helpers.t - Test new_string_source, new_string_sink, and new_appender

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
use IPC::Run qw(
    run harness
    new_string_source new_string_sink new_appender new_chunker
    :filter_imp
);
use IPC::Run::IO;

if ( IPC::Run::Win32_MODE() ) {
    plan skip_all => 'Filter integration tests not applicable on Win32';
}

plan tests => 29;

my @perl = ($^X);

{
    my $src = "hello world";
    my $filter = new_string_source(\$src);
    isa_ok( $filter, 'CODE', 'new_string_source(SCALAR) returns a coderef' );
}

{
    my $filter = new_string_source("a", "b", "c");
    isa_ok( $filter, 'CODE', 'new_string_source(LIST) returns a coderef' );
}

{
    my $out = '';
    my $filter = new_string_sink(\$out);
    isa_ok( $filter, 'CODE', 'new_string_sink returns a coderef' );
}

{
    my $filter = new_appender("\n");
    isa_ok( $filter, 'CODE', 'new_appender returns a coderef' );
}

{
    eval { new_appender(undef) };
    like( $@, qr/\$suffix undefined/, 'new_appender(undef) croaks' );
}

## Test new_string_source(SCALAR) through filter chain
{
    my $input  = "source data";
    my $output = '';
    my $h      = harness();
    my $op     = IPC::Run::IO->_new_internal(
        '<', 0, 0, 0, undef,
        new_string_sink(\$output),
        new_string_source(\$input),
    );
    $op->_init_filters;
    while ( defined $op->_do_filters($h) ) {
        last unless defined $input;
    }
    is( $output, 'source data', 'new_string_source(SCALAR) produces correct output' );
    ok( !defined $input, 'new_string_source(SCALAR) consumes the source ref' );
}

## Test new_string_source(SCALAR) with empty string
{
    my $input  = "";
    my $output = '';
    my $h      = harness();
    my $op     = IPC::Run::IO->_new_internal(
        '<', 0, 0, 0, undef,
        new_string_sink(\$output),
        new_string_source(\$input),
    );
    $op->_init_filters;
    while ( defined $op->_do_filters($h) ) {
        last unless defined $input;
    }
    is( $output, '', 'new_string_source(SCALAR) with empty string produces empty output' );
    ok( !defined $input, 'new_string_source(SCALAR) consumes empty source ref' );
}

## Test new_string_source(SCALAR) with the string "0" (false but defined)
{
    my $input  = "0";
    my $output = '';
    my $h      = harness();
    my $op     = IPC::Run::IO->_new_internal(
        '<', 0, 0, 0, undef,
        new_string_sink(\$output),
        new_string_source(\$input),
    );
    $op->_init_filters;
    while ( defined $op->_do_filters($h) ) {
        last unless defined $input;
    }
    is( $output, '0', 'new_string_source(SCALAR) handles string "0"' );
}

## Test new_string_source(LIST) with multiple items
{
    my $output = '';
    my @data   = ("alpha", "beta", "gamma");
    my $h      = harness();
    my $op     = IPC::Run::IO->_new_internal(
        '<', 0, 0, 0, undef,
        new_string_sink(\$output),
        new_string_source(@data),
    );
    $op->_init_filters;
    for ( 1 .. 100 ) {
        last unless defined $op->_do_filters($h);
    }
    is( $output, 'alphabetagamma', 'new_string_source(LIST) concatenates items' );
}

## Test new_string_source(SCALAR) with single item via ref
{
    my $input  = "only";
    my $output = '';
    my $h      = harness();
    my $op     = IPC::Run::IO->_new_internal(
        '<', 0, 0, 0, undef,
        new_string_sink(\$output),
        new_string_source(\$input),
    );
    $op->_init_filters;
    while ( defined $op->_do_filters($h) ) {
        last unless defined $input;
    }
    is( $output, 'only', 'new_string_source(SCALAR) with single item via ref' );
}

## Test new_string_source(LIST) with "0" elements
{
    my $output = '';
    my $h      = harness();
    my $op     = IPC::Run::IO->_new_internal(
        '<', 0, 0, 0, undef,
        new_string_sink(\$output),
        new_string_source("0", "1"),
    );
    $op->_init_filters;
    for ( 1 .. 100 ) {
        last unless defined $op->_do_filters($h);
    }
    is( $output, '01', 'new_string_source(LIST) handles "0" element' );
}

## Test new_string_source(SCALAR) returns correct status values
{
    my $input  = "data";
    my $output = '';
    my $h      = harness();
    my $op     = IPC::Run::IO->_new_internal(
        '<', 0, 0, 0, undef,
        new_string_sink(\$output),
        new_string_source(\$input),
    );
    $op->_init_filters;
    my $r1 = $op->_do_filters($h);
    ok( defined $r1 && $r1 == 1, 'new_string_source(SCALAR) returns 1 for non-empty data' );
    my $r2 = $op->_do_filters($h);
    ok( !defined $r2, 'new_string_source(SCALAR) returns undef (EOF) after consumption' );
}

## Test new_string_source(SCALAR) with empty returns 0 then undef
{
    my $input  = "";
    my $output = '';
    my $h      = harness();
    my $op     = IPC::Run::IO->_new_internal(
        '<', 0, 0, 0, undef,
        new_string_sink(\$output),
        new_string_source(\$input),
    );
    $op->_init_filters;
    my $r1 = $op->_do_filters($h);
    ok( defined $r1, 'new_string_source(SCALAR) with empty string does not return EOF immediately' );
    is( $r1, 0, 'new_string_source(SCALAR) with empty string returns 0' );
}

## Test new_string_source(LIST) returns undef when exhausted
{
    my $output = '';
    my $h      = harness();
    my $op     = IPC::Run::IO->_new_internal(
        '<', 0, 0, 0, undef,
        new_string_sink(\$output),
        new_string_source("x", "y"),
    );
    $op->_init_filters;
    $op->_do_filters($h);
    $op->_do_filters($h);
    my $r3 = $op->_do_filters($h);
    ok( !defined $r3, 'new_string_source(LIST) returns undef when exhausted' );
}

## Test new_string_sink accumulates correctly
{
    my $collected = '';
    my @data      = ("first", "second", "third");
    my $h         = harness();
    my $op        = IPC::Run::IO->_new_internal(
        '<', 0, 0, 0, undef,
        new_string_sink(\$collected),
        new_string_source(@data),
    );
    $op->_init_filters;
    for ( 1 .. 100 ) {
        last unless defined $op->_do_filters($h);
    }
    is( $collected, 'firstsecondthird', 'new_string_sink accumulates all data' );
}

## Test new_string_sink stays empty when source has no data
{
    my $collected = '';
    my $input;
    my $h         = harness();
    my $op        = IPC::Run::IO->_new_internal(
        '<', 0, 0, 0, undef,
        new_string_sink(\$collected),
        new_string_source(\$input),
    );
    $op->_init_filters;
    $op->_do_filters($h);
    is( $collected, '', 'new_string_sink stays empty when source is undef' );
}

## Test new_string_source with binary data (NUL bytes)
{
    my $input  = "data\x00with\x00nulls";
    my $output = '';
    my $h      = harness();
    my $op     = IPC::Run::IO->_new_internal(
        '<', 0, 0, 0, undef,
        new_string_sink(\$output),
        new_string_source(\$input),
    );
    $op->_init_filters;
    while ( defined $op->_do_filters($h) ) {
        last unless defined $input;
    }
    is( $output, "data\x00with\x00nulls", 'new_string_source handles binary data with NULs' );
}

## Test new_appender through filter chain
{
    my $output = '';
    my @data   = ("a", "b", "c");
    my $h      = harness();
    my $op     = IPC::Run::IO->_new_internal(
        '<', 0, 0, 0, undef,
        new_string_sink(\$output),
        new_appender("!"),
        new_string_source(@data),
    );
    $op->_init_filters;
    for ( 1 .. 100 ) {
        last unless defined $op->_do_filters($h);
    }
    is( $output, 'a!b!c!', 'new_appender appends suffix to each chunk in filter chain' );
}

## Test new_appender with empty suffix in filter chain
{
    my $input  = "hello";
    my $output = '';
    my $h      = harness();
    my $op     = IPC::Run::IO->_new_internal(
        '<', 0, 0, 0, undef,
        new_string_sink(\$output),
        new_appender(""),
        new_string_source(\$input),
    );
    $op->_init_filters;
    while ( defined $op->_do_filters($h) ) {
        last unless defined $input;
    }
    is( $output, 'hello', 'new_appender with empty suffix is identity in filter chain' );
}

## Integration: new_appender via run()
{
    my $out = '';
    run(
        [@perl, '-e', 'print while <STDIN>'],
        '<', new_appender("\n"), \"hello",
        '>', \$out,
    );
    is( $out, "hello\n", 'new_appender adds suffix via run()' );
}

{
    my $out = '';
    run(
        [@perl, '-e', 'print while <STDIN>'],
        '<', new_appender("XXX"), \"data",
        '>', \$out,
    );
    is( $out, "dataXXX", 'new_appender with custom suffix via run()' );
}

{
    my $out = '';
    run(
        [@perl, '-e', 'print while <STDIN>'],
        '<', new_appender(""), \"hello",
        '>', \$out,
    );
    is( $out, "hello", 'new_appender with empty suffix is identity via run()' );
}

{
    my $out = '';
    run(
        [@perl, '-e', '$/ = undef; print <STDIN>'],
        '<', new_appender("\x00"), \"binary",
        '>', \$out,
    );
    is( $out, "binary\x00", 'new_appender handles NUL byte suffix via run()' );
}

## Composition: new_appender + new_string_source in filter chain
{
    my $output = '';
    my $h      = harness();
    my $op     = IPC::Run::IO->_new_internal(
        '<', 0, 0, 0, undef,
        new_string_sink(\$output),
        new_appender("\n"),
        new_string_source("cmd1", "cmd2"),
    );
    $op->_init_filters;
    for ( 1 .. 100 ) {
        last unless defined $op->_do_filters($h);
    }
    is( $output, "cmd1\ncmd2\n", 'new_appender + new_string_source compose in filter chain' );
}

## Composition: multiple filters chained
{
    my $output = '';
    my $h      = harness();
    my $op     = IPC::Run::IO->_new_internal(
        '<', 0, 0, 0, undef,
        new_string_sink(\$output),
        new_appender("!"),
        new_appender("?"),
        new_string_source("x", "y"),
    );
    $op->_init_filters;
    for ( 1 .. 100 ) {
        last unless defined $op->_do_filters($h);
    }
    is( $output, 'x?!y?!', 'double new_appender composes correctly' );
}
