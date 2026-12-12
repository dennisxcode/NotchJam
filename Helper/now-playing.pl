# Runs notchjam_watch from the library given as the only argument.
use strict;
use warnings;
require DynaLoader;

my $path = shift or die "missing library\n";
my $library = DynaLoader::dl_load_file($path) or die DynaLoader::dl_error() . "\n";
my $watch = DynaLoader::dl_find_symbol($library, "notchjam_watch") or die "missing function\n";
&{ DynaLoader::dl_install_xsub("NotchJam::watch", $watch) }();
