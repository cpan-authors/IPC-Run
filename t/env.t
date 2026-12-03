#!/usr/bin/perl

=pod

=head1 NAME

env.t - Test suite for the C<env> option to IPC::Run

=cut

BEGIN {
    $|  = 1;
    $^W = 1;
    if ( $ENV{PERL_CORE} ) {
        chdir '../lib/IPC/Run' if -d '../lib/IPC/Run';
        unshift @INC, 'lib', '../..';
        $^X = '../../../t/' . $^X;
    }
}

use strict;
use warnings;
use Test::More;
use IPC::Run qw( run start pump finish );

plan skip_all => "$^O does not support fork" if IPC::Run::Win32_MODE();

plan tests => 9;

my $unique  = "IPCRUN_TEST_ENV_$$";
my $unique2 = "${unique}_2";

# 1. Child sees a new env variable set via the env option
{
    my $out;
    run [ $^X, '-e', "print \$ENV{$unique} || 'UNDEF'" ],
        env => { $unique => 'hello_from_parent' },
        '>', \$out;
    is( $out, 'hello_from_parent', 'child sees env variable set via env option' );
}

# 2. Parent %ENV is not modified
{
    ok( !exists $ENV{$unique}, 'parent %ENV not modified after run with env option' );
}

# 3. Child can override an existing env variable
{
    local $ENV{$unique} = 'original_value';
    my $out;
    run [ $^X, '-e', "print \$ENV{$unique}" ],
        env => { $unique => 'overridden' },
        '>', \$out;
    is( $out, 'overridden', 'env option overrides existing variable in child' );
    is( $ENV{$unique}, 'original_value', 'parent still has original value' );
}

# 4. Multiple env variables at once
{
    my $out;
    run [ $^X, '-e', "print qq{\$ENV{$unique}:\$ENV{$unique2}}" ],
        env => { $unique => 'aaa', $unique2 => 'bbb' },
        '>', \$out;
    is( $out, 'aaa:bbb', 'multiple env variables set in one call' );
}

# 5. Env with undef value deletes the variable in the child
{
    local $ENV{$unique} = 'should_vanish';
    my $out;
    run [ $^X, '-e', "print exists \$ENV{$unique} ? 'EXISTS' : 'GONE'" ],
        env => { $unique => undef },
        '>', \$out;
    is( $out, 'GONE', 'env with undef deletes variable in child' );
    is( $ENV{$unique}, 'should_vanish', 'parent still has the variable' );
}

# 6. Env applied before init subs (init can see env-set values)
{
    my $out;
    run [ $^X, '-e', "print \$ENV{$unique}" ],
        env  => { $unique => 'from_env' },
        init => sub { $ENV{$unique} = "init_saw_$ENV{$unique}" },
        '>', \$out;
    is( $out, 'init_saw_from_env', 'init sub sees env-set variables' );
}

# 7. Env works with CODE ref children
{
    my $out;
    run sub { print {*STDOUT} $ENV{$unique} || 'UNDEF' },
        env => { $unique => 'code_ref_test' },
        '>', \$out;
    is( $out, 'code_ref_test', 'CODE ref child sees env variable' );
}
