use strict;
use warnings;
use Cwd qw(abs_path getcwd);
use File::Spec;
use File::Temp qw(tempdir);
use Test::More;

plan skip_all => 'The fake executable requires Unix executable scripts' if $^O =~ /Win/;

my $suite = abs_path('test_suite/testsuite.pl');
my $original_dir = getcwd();
my $dir = tempdir('crystals test XXXXX', TMPDIR => 1, CLEANUP => 1);
my $exe = File::Spec->catfile($dir, 'crystals');

open my $fake, '>', $exe or die $!;
print {$fake} "#!$^X\n", <<'FAKE';
use strict;
use warnings;
print "output from $ENV{CRYUSEFILE}\n";
if ($ENV{CRYUSEFILE} eq 'first.tst') {
    exit 42 if $ENV{FAKE_MODE} eq 'exit';
    kill 'TERM', $$ if $ENV{FAKE_MODE} eq 'signal';
}
FAKE
close $fake or die $!;
chmod 0755, $exe or die $!;

chdir $dir or die $!;
local $ENV{CRYSDIR} = "$dir/";
local $ENV{COMPCODE} = 'unused';
local $ENV{FAKE_MODE} = 'exit';
my $output = qx{"$^X" "$suite" -s first.tst second.tst 2>&1};
my $status = $? >> 8;
is($status, 1, 'smoke test reports a failed executable');
like($output, qr/output from first\.tst/, 'executable output is visible');
like($output, qr/crystals exited with value 42/, 'exit status is reported');
unlike($output, qr/Running crystals .*second\.tst/, 'smoke test stops after failure');

$ENV{FAKE_MODE} = 'signal';
$output = qx{"$^X" "$suite" -s first.tst second.tst 2>&1};
is($? >> 8, 1, 'smoke test reports a terminated executable');
like($output, qr/crystals died with signal \d+/, 'signal is reported');
unlike($output, qr/Running crystals .*second\.tst/, 'smoke test stops after a signal');

$ENV{FAKE_MODE} = 'success';
$output = qx{"$^X" "$suite" -s first.tst second.tst 2>&1};
is($? >> 8, 0, 'successful smoke tests pass');
like($output, qr/output from second\.tst/, 'successful smoke test runs remaining cases');

chdir $original_dir or die $!;
done_testing();
