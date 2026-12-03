#!/usr/bin/perl

=pod

=head1 NAME

string_source_sink.t - Test new_string_source and new_string_sink

=cut

use strict;
use warnings;

BEGIN {
    $| = 1;
    $^W = 1;
    if ( $ENV{PERL_CORE} ) {
        chdir '../lib/IPC/Run' if -d '../lib/IPC/Run';
        unshift @INC, 'lib', '../..';
        $^X = '../../../t/' . $^X;
    }
}

use Test::More tests => 30;
require './t/lib/Test.pm';
IPC::Run::Test->import();
use IPC::Run qw( new_string_source new_string_sink :filter_imp );

## new_string_source: scalar ref
{
    my $data = "hello";
    my $src  = new_string_source( \$data );
    my ( $in, $out ) = ( "", "" );
    my $r = $src->( \$in, \$out );
    is( $r,   1,       "scalar ref: returns 1" );
    is( $out, "hello", "scalar ref: output correct" );
    ok( !defined $data, "scalar ref: drains source to undef" );
    $out = "";
    $r = $src->( \$in, \$out );
    ok( !defined $r, "scalar ref: EOF after drain" );
}

## new_string_source: plain string (was crashing before fix)
{
    my $src = new_string_source("world");
    my ( $in, $out ) = ( "", "" );
    my $r = $src->( \$in, \$out );
    is( $r,   1,       "plain string: returns 1" );
    is( $out, "world", "plain string: output correct" );
    $out = "";
    $r = $src->( \$in, \$out );
    ok( !defined $r, "plain string: EOF after drain" );
}

## new_string_source: multiple strings
{
    my $src = new_string_source( "a", "b", "c" );
    my ( $in, $out ) = ( "", "" );
    my @got;
    while ( defined( my $r = $src->( \$in, \$out ) ) ) {
        push @got, $out if length $out;
        $out = "";
    }
    is_deeply( \@got, [qw(a b c)], "multi-arg: yields each string in order" );
}

## new_string_source: array ref
{
    my @data = ( "x", "y" );
    my $src  = new_string_source( \@data );
    my ( $in, $out ) = ( "", "" );
    my @got;
    while ( defined( my $r = $src->( \$in, \$out ) ) ) {
        push @got, $out if length $out;
        $out = "";
    }
    is_deeply( \@got, [qw(x y)], "array ref: yields each element" );
    is( scalar @data, 0, "array ref: source array drained" );
}

## new_string_source: empty string returns 0 (not EOF)
{
    my $data = "";
    my $src  = new_string_source( \$data );
    my ( $in, $out ) = ( "", "" );
    my $r = $src->( \$in, \$out );
    is( $r, 0, "empty scalar ref: returns 0 (try again), not undef (EOF)" );
}

## new_string_source: empty element in array returns 0
{
    my $src = new_string_source( ["", "data"] );
    my ( $in, $out ) = ( "", "" );
    my $r = $src->( \$in, \$out );
    is( $r, 0, "empty array element: returns 0" );
    $out = "";
    $r = $src->( \$in, \$out );
    is( $r,   1,      "next element: returns 1" );
    is( $out, "data", "next element: correct data" );
}

## Integration: exercise source+sink through the full filter chain
# filter_tests runs 8 assertions each
filter_tests(
    "string_source scalar ref via chain",
    "hello world",
    "hello world",
);

filter_tests(
    "string_source array via chain",
    [qw( foo bar baz )],
    [qw( foo bar baz )],
);
