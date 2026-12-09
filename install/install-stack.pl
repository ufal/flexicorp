#!/usr/bin/env perl
# install-stack.pl - install or upgrade the TEITOK query stack:
#
#   teitok      TEITOK itself: its checkout is pulled, and the TEITOK tool it still needs
#               (tt-xpath, tt-cwb-encode, tt-cwb-xidx) rebuilt when its sources changed
#   flexicorp   Python package in TEITOK's venv (multi-engine corpus access)
#   pages       flexicorp's TEITOK pages, installed into the shared project
#   flexencoder TEITOK XML -> CWB / Pando / xidx encoder
#   pando       pando, pando-index, pando-server, libflexicorp_pando, flexicorp-pando
#   fqs         FQS query / reindex service (systemd, launchd, or a start script)
#   manatee     native Manatee for FQS (libfqs_manatee), built from a manatee-open source tree;
#               only where one is given (--manatee-src DIR, remembered) — skipped otherwise
#   portal      the FQS portal (one TEITOK project that searches many FQS corpora), into the
#               projects given with --portal DIR (remembered) — skipped otherwise
#   flexitools  flexitools-core's shared TEITOK PHP (job runner, guards; teitok_modules/install-flexitools.pl): the
#               pages of xmlindexer (and other tools) need it. Optional: skipped, with a note, where its
#               repository cannot be reached
#   xmlindexer  the XML byte-range indexer (xmlindexer program, C++17 + cmake + expat) and its TEITOK pages
#               (the XML search; the program is what TEITOK's TTXML and xmlhandle use for big files when it is
#               on the PATH). Optional: skipped, with a note, where there is no compiler, cmake or expat, or
#               its repository cannot be reached
#   geomap      the geomap pages (atlas, area maps: teitok_modules/install-geomap.pl), from its
#               checkout in the git folder (<git folder>/geomap) — skipped where there is none.
#               The atlas came with flexicorp's pages before: where geomap is not installed, the
#               atlas installed then stays as it is
#
# It works on an existing TEITOK installation: it finds where TEITOK lives
# (Apache .htaccess or vhost SetEnv, nginx fastcgi_param, php-fpm env[], the
# Scripts symlink, the usual places), which user runs PHP, and the shared
# project, and changes nothing in TEITOK's configuration except adding
# settings that are not there yet. Re-running it upgrades the stack: it brings the
# checkouts to the versions of its channel (as their owner; see --channel), then rebuilds
# and installs only the components whose sources changed since the last install (clean
# builds, atomic installs); --force rebuilds them anyway. When that updated this installer
# itself, it restarts with the new version.
# install-teitok.pl runs it at the end of a fresh install and for --upgrade.
#
# Usage:
#   sudo perl install-stack.pl [options]
#
#   --detect              only print what was found (as KEY=VALUE lines) and exit
#   --check               only run the checks (check-stack.pl) and exit
#   -q, --yes             no questions: accept what was detected (an installation
#                         confirmed once is not asked about again)
#   --teitok-root DIR     the TEITOK checkout (TT_ROOT)          [detected]
#   --shared DIR          the TEITOK shared project (TT_SHARED)  [detected]
#   --modules DIR         the TEITOK modules layer (TT_MODULES), when the server has one  [detected]:
#                         flexicorp's TEITOK pages go there (install-level, outside the web root) instead of
#                         into the shared project
#   --web-user USER       the user PHP runs as                    [detected]
#   --git-folder DIR      where flexicorp, pando, fqs and flexencoder are checked out
#                         [the folder of the flexicorp checkout this script runs from;
#                          else the one the previous run used; else next to TEITOK]
#   --prefix DIR          binaries and libraries (default /usr/local)
#   --only LIST           comma-separated subset of: teitok,flexicorp,pages,flexencoder,pando,fqs,manatee,portal,flexitools,xmlindexer,geomap
#   --skip LIST           components to leave out
#   --channel stable|edge which versions to install, kept for later runs (and --cron):
#                         stable   released versions: each repository's `stable` branch,
#                                  which a release moves to its new tag (followed both
#                                  ways: a rollback moves it back); in a repository with a
#                                  `dev` branch and no `stable` branch, its `main` (the
#                                  branch model where main = released, dev = development;
#                                  dev/BRANCH-MODEL-MIGRATION.md). The default for a
#                                  first install
#                         edge     the newest commits: every checkout follows the edge
#                                  branch (--edge-branch, git pull --ff-only); a checkout on
#                                  another branch of its own keeps following that one. A
#                                  checkout a stable run left on `stable`, or a fresh clone
#                                  (GitHub's default branch may be `stable`), goes to the edge
#                                  branch. An installation from before channels existed
#                                  stays on edge
#   --edge-branch NAME    the branch the edge channel follows in each repository; kept for
#                         later runs. Default: `dev` in a repository that has one, else
#                         `main`. A repository without the branch: its checkout follows the
#                         branch it is on, as before
#                         TEITOK is pulled in both (it is not released with the stack)
#   --flexicorp-repo URL  (default https://github.com/ufal/flexicorp.git; a local path works)
#   --flexicorp-ref REF   a branch, tag or commit for this component in either channel (a
#                         branch is followed from then on); kept for later runs, '' clears it
#   --pando-repo URL      (default https://github.com/ufal/pando.git)
#   --pando-ref REF
#   --fqs-repo URL        (default https://github.com/ufal/fqs.git)
#   --fqs-ref REF
#   --flexencoder-repo URL (default https://github.com/ufal/flexencoder.git; flexencoder and
#                         the pando adapter libflexicorp_pando)
#   --flexencoder-ref REF
#   --flexitools-repo URL (default https://github.com/ufal/flexitools-core.git)
#   --flexitools-ref REF
#   --xmlindexer-repo URL (default https://github.com/ufal/xmlindexer.git)
#   --xmlindexer-ref REF
#   --geomap-ref REF      a branch, tag or commit for the geomap checkout (it is not cloned: check it
#                         out into the git folder to install it)
#   --manatee-src DIR     a manatee-open source tree configured as KonText's Manatee is
#                         (./configure --with-pcre2 --disable-python): FQS gets native Manatee
#                         (fqs/manatee/install-lib.sh). Remembered: later runs rebuild the library
#                         when fqs/manatee/ or the tree changed
#   --portal DIR[,DIR]    install the FQS portal into these TEITOK projects (never the shared one;
#                         teitok_modules/portal/README.md). Remembered: later runs update them.
#                         A project with a Sources/startup.php of its own keeps it: the run says
#                         which two lines to add. --portal '' forgets the projects (their files stay;
#                         install-portal.pl --remove removes them)
#   --no-pull             use the existing checkouts as they are (whatever the channel)
#   --force [LIST]        rebuild and reinstall even when the sources did not change:
#                         every component, or the comma-separated ones in LIST
#   --cron                for unattended updates (cron, a systemd timer): no questions,
#                         no output and no log when nothing changed; a summary (which cron
#                         mails) when something was updated, a pull failed or a step failed.
#                         Exits quietly when another run is still busy.
#                         e.g. /etc/cron.d/teitok-stack:
#                           30 3 * * * root perl /path/to/flexicorp/install/install-stack.pl --cron
#
#   --auto-update [HH:MM] set up a nightly run with --cron (default 02:00): a systemd timer
#                         (teitok-stack-update.timer), else /etc/cron.d/teitok-stack, on
#                         macOS a launchd job. A first interactive run offers this itself.
#   --no-auto-update      remove that nightly run (and do not offer it again)
#
# Only one run at a time (a lock in PREFIX/share/teitok-stack). FQS is not restarted while
# it runs a reindex job: the restart is postponed (marked in PREFIX/share/teitok-stack) and
# done by the next run once the jobs have finished.
#   --no-deps             do not install system packages (compilers, RE2, Rust, ...)
#   --fqs-admin EMAIL     TEITOK user allowed into the FQS admin (only set when
#                         flexicorp/fqs_admin_users is not set yet)
#   --no-check            skip the checks at the end
#   --no-frontends        leave the files of other frontends (KonText, …) alone: by
#                         default the FQS service gets write access to the files its
#                         frontend modules edit (KonText's corplist.xml,
#                         pando_corpora.json, the Manatee registry/data/vert folders):
#                         a systemd ReadWritePaths drop-in, and an ACL (or group write)
#                         for the service user — owners and other permissions stay
#
# Log: /var/log/teitok-install/stack-<time>.log (macOS: /Library/Logs/teitok-install/).
use strict;
use warnings;
use File::Basename qw(dirname basename);
use File::Path qw(make_path remove_tree);
use File::Copy qw(copy);
use File::Spec;
use Cwd qw(abs_path getcwd);
use POSIX qw(strftime);
use Getopt::Long qw(:config no_ignore_case bundling);
use Digest::SHA qw(sha1_hex);

my $VERSION = '0.3.0';
my %o = (
	prefix         => '/usr/local',
	'flexicorp-repo' => 'https://github.com/ufal/flexicorp.git',
	'pando-repo'     => 'https://github.com/ufal/pando.git',
	'fqs-repo'       => 'https://github.com/ufal/fqs.git',
	'flexencoder-repo' => 'https://github.com/ufal/flexencoder.git',
	'xmlindexer-repo'  => 'https://github.com/ufal/xmlindexer.git',
	'flexitools-repo'  => 'https://github.com/ufal/flexitools-core.git',
	only => '', skip => '',
);    # channel and *-ref: undefined when not given (then the kept ones count)
my @ORIG_ARGV = @ARGV;    # to restart with the same options when the pull updated this script
GetOptions( \%o, 'detect', 'check', 'q|yes', 'teitok-root=s', 'shared=s', 'modules=s', 'web-user=s', 'git-folder=s', 'channel=s', 'edge-branch=s',
	'prefix=s', 'only=s', 'skip=s', 'flexicorp-repo=s', 'flexicorp-ref=s', 'pando-repo=s', 'pando-ref=s', 'fqs-repo=s', 'fqs-ref=s', 'flexencoder-repo=s', 'flexencoder-ref=s', 'xmlindexer-repo=s', 'xmlindexer-ref=s', 'flexitools-repo=s', 'flexitools-ref=s', 'geomap-ref=s',
	'manatee-src=s', 'portal=s', 'no-pull', 'no-deps', 'fqs-admin=s', 'no-check', 'no-frontends', 'force:s', 'cron', 'auto-update:s', 'no-auto-update', 'help|h' ) or exit 2;
my $CRON = $o{cron} ? 1 : 0;
$o{q} = 1 if $CRON;
if ( $o{help} ) { usage(); exit 0; }

my $OS   = $^O;                                   # linux, darwin, freebsd
my $MAC  = $OS eq 'darwin';
my $ME   = abs_path($0);
my $HERE = dirname($ME);                           # .../flexicorp/install
my $STAMP = strftime( '%Y%m%d-%H%M%S', localtime );
my $ME_SHA = do { open my $fh, '<', $ME; local $/; my $c = <$fh> // ''; sha1_hex($c) };   # to notice a pull that updates this script

# ── logging ──────────────────────────────────────────────────────────────────
my $LOGDIR = $MAC ? '/Library/Logs/teitok-install' : '/var/log/teitok-install';
make_path($LOGDIR) unless -d $LOGDIR;
$LOGDIR = '/tmp' unless -w $LOGDIR;
my $LOG = "$LOGDIR/stack-$STAMP.log";
open( my $LOGFH, '>>', $LOG ) or die "cannot write $LOG: $!\n";
{ my $old = select($LOGFH); $| = 1; select($old); }
$| = 1;

sub logline { print $LOGFH @_; }
# --cron: everything goes to the log only; the summary at the end decides what is printed
sub say_ { my $m = join( '', @_ ); print $m unless $CRON; logline($m); }
my @WARNINGS;
sub step { my $m = shift; say_("\n== $m\n"); }
sub warn_ { push @WARNINGS, join( '', @_ ); say_( "  warning: ", @_, "\n" ); }
sub fail {
	my $m = shift;
	my $out = "\n!!!! $m\n     full log: $LOG\n";
	print $out;    # also with --cron: this is what cron mails
	logline($out);
	exit 1;
}
sub q_ { my $s = shift; return $s if $s =~ m{^[\w./:=+,@%-]+$}; $s =~ s/'/'\\''/g; return "'$s'"; }
sub cmdline { return join( ' ', map { q_($_) } @_ ); }

# run a command (list), output to the log; on failure show the tail and die (unless $soft)
sub run {
	my ( $desc, $cmd, %opt ) = @_;
	my $line = ref $cmd ? cmdline(@$cmd) : $cmd;
	my $env = '';
	if ( $opt{env} ) { $env = join( ' ', map { "$_=" . q_( $opt{env}{$_} ) } sort keys %{ $opt{env} } ) . ' '; }
	my $cd = $opt{cwd} ? 'cd ' . q_( $opt{cwd} ) . ' && ' : '';
	say_("  $desc ...\n") if $desc;
	logline("\$ $cd$env$line\n");
	my $rc = system( "$cd${env}$line >>" . q_($LOG) . " 2>&1" );
	if ( $rc != 0 ) {
		return 0 if $opt{soft};
		my $tail = `tail -25 $LOG`;
		print "\n----- last lines of the log -----\n$tail---------------------------------\n";
		fail("$desc failed (exit " . ( $rc >> 8 ) . ")");
	}
	return 1;
}
sub capture { my $c = shift; $c .= ' 2>/dev/null' if $c !~ /2>/; my $out = `$c`; $out = '' unless defined $out; chomp $out; return $out; }
sub have { my $c = shift; return capture("command -v $c") ne ''; }

sub ask {
	my ( $q, $default ) = @_;
	return $default if $o{q} || !-t STDIN;
	print "$q [$default] ";
	my $a = <STDIN>; $a = '' unless defined $a; chomp $a;
	return $a eq '' ? $default : $a;
}
sub yes { my ( $q, $def ) = @_; my $a = ask( $q, $def ? 'y' : 'n' ); return $a =~ /^y/i; }

# The files FQS's frontend modules edit (KonText's corplist.xml and pando_corpora.json,
# the Manatee registry, data and vert folders; `fqs frontends paths` lists them) must be
# writable for the FQS service: its systemd unit has ProtectSystem=strict, so their
# folders go in a ReadWritePaths drop-in, and the service user gets write access by an ACL (owner,
# group and mode stay as KonText has them), else — when the file's group is root — by
# group write for the service group. Folders get a default ACL too, so that what FQS
# creates there stays writable for it.
sub frontend_access {
	my ( $fqs, $user, $group ) = @_;
	return unless -x $fqs;
	my $json = capture( q_($fqs) . ' frontends paths' );
	return if $json eq '';
	require JSON::PP;
	my $d = eval { JSON::PP::decode_json($json) } or return;
	my @paths = @{ $d->{paths} || [] };
	return unless @paths;
	say_("  frontends: write access for $user to the files FQS edits for them\n");
	my $acl = have('setfacl');
	my @rw;
	for my $p (@paths) {
		my $path = $p->{path};
		if ( $p->{dir} && !-d $path ) {
			# the data / vert folders next to an existing Manatee registry folder
			if ( -d dirname($path) ) { run( "create $path", [ 'install', '-d', '-m', '0755', $path ] ); }
			else { next; }
		}
		next unless -e $path;
		# the folder, not the file: a bind-mounted file would keep pointing at the old
		# one when KonText's deployment replaces it. What may be written there is
		# still decided by the permissions below (write access to the file only).
		my $rwp = $p->{dir} ? $path : dirname($path);
		push @rw, $rwp unless grep { $_ eq $rwp } @rw;
		my $ok = system( as_user( $user, 'test', '-w', $path ) ) == 0;
		if ( !$ok ) {
			if ($acl) {
				my $perm = $p->{dir} ? 'rwx' : 'rw';
				run( "ACL $user:$perm on $path", [ 'setfacl', '-m', "u:$user:$perm", $path ], soft => 1 )
					or warn_("setfacl failed on $path");
				run( '', [ 'setfacl', '-d', '-m', "u:$user:rwx", $path ], soft => 1 ) if $p->{dir};
			} elsif ( ( stat($path) )[5] == 0 ) {
				run( "group $group, group write on $path", [ 'chgrp', $group, $path ] );
				run( '', [ 'chmod', $p->{dir} ? 'g+rwxs' : 'g+rw', $path ] );
			} else {
				warn_("$user cannot write $path (and setfacl is not installed): give it write access, e.g. apt install acl && setfacl -m u:$user:rw $path");
			}
		}
		say_("    $path\n");
	}
	if ( -d '/run/systemd/system' && @rw ) {
		my $dir = '/etc/systemd/system/fqs.service.d';
		make_path($dir);
		open my $fh, '>', "$dir/frontends.conf" or return warn_("cannot write $dir/frontends.conf: $!");
		print $fh "# written by install-stack.pl: files and folders FQS's frontend modules edit\n"
			. "# (`fqs frontends paths`); '-' = ignore when missing\n[Service]\n";
		print $fh "ReadWritePaths=-$_\n" for @rw;
		close $fh;
		say_("    systemd: $dir/frontends.conf (ReadWritePaths)\n");
	}
}

# run as another user: runuser (Linux, works with nologin shells) or sudo. With that
# user's HOME (runuser keeps root's otherwise), so git finds their ssh keys, known_hosts and
# credential helper; an ssh agent passed through sudo (--preserve-env=SSH_AUTH_SOCK) too.
sub as_user {
	my ( $user, @cmd ) = @_;
	my $cur = getpwuid($<);
	return @cmd if !defined $user || $user eq '' || $user eq $cur;
	my @pw = getpwnam($user);
	my @env = ( 'env', ( @pw && $pw[7] ? ( "HOME=$pw[7]" ) : () ), "USER=$user", "LOGNAME=$user",
		( $ENV{SSH_AUTH_SOCK} ? ( "SSH_AUTH_SOCK=$ENV{SSH_AUTH_SOCK}" ) : () ) );
	return ( 'runuser', '-u', $user, '--', @env, @cmd ) if !$MAC && have('runuser');
	return ( 'sudo', '-H', '-u', $user, @env, @cmd );
}

sub usage { open my $me, '<', $0 or return; while (<$me>) { next if /^#!/; last unless /^#/; s/^# ?//; print; } }

my @PATHS_EXTRA = ( '/usr/local/bin', '/usr/sbin', '/sbin', '/opt/homebrew/bin', '/opt/rust/cargo/bin' );
$ENV{PATH} = join( ':', grep { -d $_ } ( split( /:/, $ENV{PATH} || '/usr/bin:/bin' ), @PATHS_EXTRA ) );

if ( $< != 0 && !$o{detect} && !$o{check} ) {
	fail("run as root (sudo perl $0 ...): it installs into $o{prefix} and runs builds as other users");
}

# one run at a time: two runs would remove each other's build folders (a lock held until the
# process ends; a restart with a newer version of this script takes it over)
my $LOCKFH;
if ( !$o{detect} && !$o{check} ) {
	use Fcntl qw(:flock);
	my $ld = "$o{prefix}/share/teitok-stack";
	make_path($ld) unless -d $ld;
	open( $LOCKFH, '>>', "$ld/install.lock" ) or fail("cannot open $ld/install.lock: $!");
	if ( !flock( $LOCKFH, LOCK_EX | LOCK_NB ) ) {
		if ($CRON) { close $LOGFH; unlink $LOG; exit 0; }    # the previous run is still busy: next time
		fail("another install-stack.pl is running (lock: $ld/install.lock)");
	}
}

# ── platform ────────────────────────────────────────────────────────────────
sub detect_pkg {
	return 'brew'   if $MAC;
	return 'apt'    if have('apt-get');
	return 'dnf'    if have('dnf');
	return 'yum'    if have('yum');
	return 'zypper' if have('zypper');
	return 'apk'    if have('apk');
	return 'pacman' if have('pacman');
	return 'pkg'    if have('pkg') && $OS eq 'freebsd';
	return '';
}
my $PKG  = detect_pkg();
my $INIT = $MAC ? 'launchd' : ( -d '/run/systemd/system' ? 'systemd' : 'none' );
my $SUDO_USER = $ENV{SUDO_USER} || '';

# ── detection of an existing TEITOK ─────────────────────────────────────────
my @WEBROOTS = ( '/var/www/html', '/srv/www/htdocs', '/var/www/localhost/htdocs', '/srv/http',
	'/usr/local/www/apache24/data', '/Library/WebServer/Documents', '/opt/homebrew/var/www',
	'/usr/local/var/www', '/var/www' );

sub read_file { my $f = shift; open my $fh, '<', $f or return ''; local $/; my $s = <$fh>; close $fh; return $s // ''; }
# the channel kept for an installation: KEY=VALUE lines (channel=stable|edge, pando-ref=REF, …)
sub read_kept { my %h; for ( split /\n/, read_file(shift) ) { $h{$1} = $2 if /^([\w-]+)=(.*)$/; } return %h; }

sub detect_teitok {
	my %d = ( how => [] );
	my %env;    # TT_ROOT / TT_SHARED / TT_MODULES / SMARTY_DIR => [value, source]
	my $note = sub { my ( $k, $v, $src ) = @_; return if !defined $v || $v eq '' || $env{$k}; $v =~ s/^["']|["']$//g; $env{$k} = [ $v, $src ]; };

	# 1. Apache: <webroot>/teitok/.htaccess, then SetEnv in the server config
	for my $w (@WEBROOTS) {
		my $ht = "$w/teitok/.htaccess";
		next unless -r $ht;
		my $s = read_file($ht);
		while ( $s =~ /^\s*SetEnv\s+(TT_ROOT|TT_SHARED|TT_MODULES|SMARTY_DIR)\s+(\S+)/mg ) { $note->( $1, $2, $ht ); }
		$d{webroot} //= $w;
		$d{apache_htaccess} = $ht;
	}
	my @apconf = grep { -d $_ } ( '/etc/apache2', '/etc/httpd', '/usr/local/etc/apache24', '/opt/homebrew/etc/httpd', '/usr/local/etc/httpd' );
	if (@apconf) {
		my $g = capture( 'grep -rhE "^[[:space:]]*SetEnv[[:space:]]+TT_(ROOT|SHARED|MODULES)" ' . join( ' ', map { q_($_) } @apconf ) );
		while ( $g =~ /SetEnv\s+(TT_ROOT|TT_SHARED|TT_MODULES|SMARTY_DIR)\s+(\S+)/g ) { $note->( $1, $2, 'apache config' ); }
	}
	# 2. nginx: fastcgi_param in the full configuration
	if ( have('nginx') ) {
		my $n = capture('nginx -T 2>&1');
		while ( $n =~ /fastcgi_param\s+(TT_ROOT|TT_SHARED|TT_MODULES|SMARTY_DIR)\s+([^;\s]+)\s*;/g ) { $note->( $1, $2, 'nginx config' ); }
		$d{nginx_teitok} = 1 if $n =~ /TT_ROOT|TT_SHARED|\/teitok/;
	}
	# 3. php-fpm pools: env[TT_ROOT] = ...
	for my $pool ( glob('/etc/php/*/fpm/pool.d/*.conf'), glob('/etc/php-fpm.d/*.conf'), glob('/etc/php*/php-fpm.d/*.conf'),
		glob('/usr/local/etc/php-fpm.d/*.conf'), glob('/opt/homebrew/etc/php/*/php-fpm.d/*.conf') ) {
		my $s = read_file($pool);
		while ( $s =~ /^\s*env\[(TT_ROOT|TT_SHARED|TT_MODULES|SMARTY_DIR)\]\s*=\s*(\S+)/mg ) { $note->( $1, $2, $pool ); }
	}

	# shared project
	if ( $o{shared} ) { $d{shared} = $o{shared}; push @{ $d{how} }, "shared: --shared"; }
	elsif ( $env{TT_SHARED} ) { $d{shared} = $env{TT_SHARED}[0]; push @{ $d{how} }, "shared: TT_SHARED in $env{TT_SHARED}[1]"; }
	if ( !$d{shared} ) {
		for my $w (@WEBROOTS) {
			next unless -d "$w/teitok";
			if ( -f "$w/teitok/shared/Resources/settings.xml" ) { $d{shared} = "$w/teitok/shared"; push @{ $d{how} }, 'shared: <webroot>/teitok/shared'; last; }
			for my $p ( sort glob("$w/teitok/*") ) {
				next unless -f "$p/Resources/userlist.xml" && -f "$p/Resources/settings.xml";
				if ( read_file("$p/Resources/userlist.xml") =~ /projects="all"/ ) { $d{shared} = $p; push @{ $d{how} }, "shared: $p (admin for all projects)"; last; }
			}
			last if $d{shared};
		}
	}
	# modules layer (optional: install-level, outside the web root)
	if ( $o{modules} ) { $d{modules} = $o{modules}; push @{ $d{how} }, 'modules: --modules'; }
	elsif ( $env{TT_MODULES} ) { $d{modules} = $env{TT_MODULES}[0]; push @{ $d{how} }, "modules: TT_MODULES in $env{TT_MODULES}[1]"; }
	$d{modules} =~ s{/+$}{} if $d{modules};
	if ( $d{shared} ) {
		$d{shared} =~ s{/+$}{};
		$d{teitok_dir} = dirname( $d{shared} );
		$d{webroot} = dirname( $d{teitok_dir} ) if !$d{webroot} || index( $d{teitok_dir}, $d{webroot} ) != 0;
	}

	# TEITOK checkout
	my @ttc;
	push @ttc, [ $o{'teitok-root'}, '--teitok-root' ] if $o{'teitok-root'};
	push @ttc, [ $env{TT_ROOT}[0], "TT_ROOT in $env{TT_ROOT}[1]" ] if $env{TT_ROOT};
	if ( $d{teitok_dir} && -l "$d{teitok_dir}/Scripts" ) {
		my $t = readlink("$d{teitok_dir}/Scripts"); $t = abs_path("$d{teitok_dir}/$t") if $t !~ m{^/};
		push @ttc, [ dirname($t), "the $d{teitok_dir}/Scripts symlink" ] if $t;
	}
	if ( $d{shared} && -f "$d{shared}/index.php" && read_file("$d{shared}/index.php") =~ /\$ttroot\s*=\s*["']([^"']+)["']/ ) {
		push @ttc, [ $1, "$d{shared}/index.php" ];
	}
	push @ttc, map { [ $_, 'a usual place' ] } grep { -f "$_/common/Sources/main.php" }
		( '/home/git/TEITOK', glob('/home/*/git/TEITOK'), glob('/home/*/Git/TEITOK'), glob('/home/*/TEITOK'),
		  glob('/opt/*/TEITOK'), glob('/srv/*/TEITOK'), glob('/usr/local/*/TEITOK'), glob('/Users/*/git/TEITOK'), glob('/Users/*/Git/TEITOK') );
	for my $c (@ttc) {
		my ( $p, $src ) = @$c;
		$p =~ s{/+$}{};
		next unless -f "$p/common/Sources/main.php";
		$d{teitok_root} = $p; push @{ $d{how} }, "TEITOK checkout: $src"; last;
	}

	# web user: owner of the shared project, else the web server's user
	if ( $o{'web-user'} ) { $d{web_user} = $o{'web-user'}; push @{ $d{how} }, 'web user: --web-user'; }
	elsif ( $d{shared} && -d "$d{shared}/Resources" ) {
		my $uid = ( stat("$d{shared}/Resources") )[4];
		my $u = getpwuid($uid);
		if ( $u && $u ne 'root' ) { $d{web_user} = $u; push @{ $d{how} }, "web user: owner of $d{shared}/Resources"; }
	}
	if ( !$d{web_user} ) {
		for my $u ( 'www-data', 'apache', 'nginx', 'wwwrun', 'http', 'www', '_www' ) {
			if ( defined getpwnam($u) ) { $d{web_user} = $u; push @{ $d{how} }, "web user: $u exists on this system"; last; }
		}
	}
	if ( $d{web_user} ) { my @pw = getpwnam( $d{web_user} ); $d{web_group} = getgrgid( $pw[3] ) // $d{web_user} if @pw; }

	# web server serving TEITOK
	$d{webserver} = $d{nginx_teitok} ? 'nginx' : ( $d{apache_htaccess} ? 'apache' : ( have('nginx') ? 'nginx' : ( have('apache2ctl') || have('apachectl') || have('httpd') ? 'apache' : '' ) ) );

	# venv
	if ( $d{shared} ) {
		my $set = read_file("$d{shared}/Resources/settings.xml");
		if ( $set =~ /<defaults\b[^>]*>.*?<base\b[^>]*\bvenv="([^"]+)"/s ) { $d{venv} = $1; push @{ $d{how} }, 'venv: defaults/base/venv'; }
		$d{venv} //= "$d{shared}/Resources/venv";
	}
	return \%d;
}

# ── main ────────────────────────────────────────────────────────────────────
my $D = detect_teitok();
if ( $o{detect} ) {
	for my $k (qw(teitok_root shared modules teitok_dir webroot web_user web_group webserver venv)) { print uc($k), '=', ( $D->{$k} // '' ), "\n"; }
	print "HOW=$_\n" for @{ $D->{how} };
	print "OS=$OS\nPKG=$PKG\nINIT=$INIT\n";
	my $sd = "$o{prefix}/share/teitok-stack";
	my %kept = read_kept("$sd/channel");
	print "CHANNEL=", $kept{channel} // ( -f "$sd/manifest.json" ? 'edge' : 'stable' ), "\n";
	for ( grep { /-ref$/ } sort keys %kept ) { ( my $k = uc $_ ) =~ tr/-/_/; print "$k=$kept{$_}\n"; }
	exit( $D->{shared} && $D->{teitok_root} ? 0 : 3 );
}
if ( $o{check} ) { exec( 'perl', "$HERE/check-stack.pl", ( $D->{shared} ? ( '--shared', $D->{shared} ) : () ), ( $D->{web_user} ? ( '--web-user', $D->{web_user} ) : () ), '--prefix', $o{prefix} ); }

say_("TEITOK stack installer $VERSION  (log: $LOG)\n");
step('Existing TEITOK installation');
say_("  $_\n") for map { "found $_" } @{ $D->{how} };
fail("no TEITOK checkout found (common/Sources/main.php); pass --teitok-root DIR") unless $D->{teitok_root};
fail("no TEITOK shared project found; pass --shared DIR") unless $D->{shared} && -d $D->{shared};
fail("no web user found; pass --web-user USER") unless $D->{web_user};
say_ sprintf "  %-16s %s\n" x 6, 'TEITOK checkout', $D->{teitok_root}, 'shared project', $D->{shared}, 'web user', "$D->{web_user} (group $D->{web_group})",
	'web server', ( $D->{webserver} || '?' ), 'venv', $D->{venv}, 'system', "$OS, $PKG, init: $INIT";
logline("teitok_root=$D->{teitok_root} shared=$D->{shared} web_user=$D->{web_user} webserver=" . ( $D->{webserver} // '' ) . "\n");
# asked once: an installation confirmed before (or installed into by a previous run) is not
# asked about again
my $PREFIX = $o{prefix};
my $MANIFEST = "$PREFIX/share/teitok-stack/manifest.json";
my $CONFIRMED = "$PREFIX/share/teitok-stack/confirmed";
my $THIS_INSTALL = "teitok_root=$D->{teitok_root}\nshared=$D->{shared}\nweb_user=$D->{web_user}\n";
{
	my $mf = read_file($MANIFEST);
	my %m = map { ( $_ => ( $mf =~ /"$_"\s*:\s*"([^"]*)"/ ? $1 : '' ) ) } qw(teitok_root shared web_user);
	my $known = read_file($CONFIRMED) eq $THIS_INSTALL
		|| ( $m{teitok_root} eq $D->{teitok_root} && $m{shared} eq $D->{shared} && $m{web_user} eq $D->{web_user} );
	if ( $known || $ENV{TEITOK_STACK_CONFIRMED} ) {
		say_("  (the installation the previous run used: not asking again)\n");
	} elsif ( !$o{q} && -t STDIN && !yes( "Is this the installation to add the query stack to?", 1 ) ) {
		say_("Stopped: re-run with --teitok-root / --shared / --web-user to point at the right one.\n");
		exit 0;
	}
	make_path( dirname($CONFIRMED) );
	if ( open my $cf, '>', $CONFIRMED ) { print $cf $THIS_INSTALL; close $cf; }
}

my %want = map { $_ => 1 } qw(teitok flexicorp pages flexencoder pando fqs manatee portal flexitools xmlindexer geomap);
if ( $o{only} ) { %want = map { $_ => 1 } split /[,\s]+/, $o{only}; }
delete $want{$_} for split /[,\s]+/, $o{skip};

# ── channel: stable (released versions) or edge (the newest commits) ─────────────
# Kept per installation, with any --X-ref, so that later runs and the nightly --cron run stay
# on it. A first install is stable; an installation from before channels existed (a manifest,
# no channel file) keeps following its branches.
my $CHANNEL_FILE = "$PREFIX/share/teitok-stack/channel";
my %KEPT = read_kept($CHANNEL_FILE);
my $CHANNEL = $o{channel} // $KEPT{channel} // ( -f $MANIFEST ? 'edge' : 'stable' );
fail("--channel is stable or edge, not '$CHANNEL'") unless $CHANNEL =~ /^(?:stable|edge)$/;
my $CHANNEL_WHY = defined $o{channel} ? '--channel' : defined $KEPT{channel} ? "kept in $CHANNEL_FILE"
	: -f $MANIFEST ? 'an installation from before channels: it keeps following the branches' : 'a first install';
my %REF;    # component => the branch, tag or commit asked for ('' = what its channel says)
for my $c (qw(flexicorp pando fqs flexencoder flexitools xmlindexer geomap)) { $REF{$c} = $o{"$c-ref"} // $KEPT{"$c-ref"} // ''; }
# the branch edge follows: named, not "the remote's default", which may be `stable`. Not given:
# per repository `dev` where it has one (main = released, dev = development), else `main`
my $EDGE_BRANCH = $o{'edge-branch'} // $KEPT{'edge-branch'} // '';
fail("--edge-branch '$EDGE_BRANCH' is not a branch name") unless $EDGE_BRANCH eq '' || ( $EDGE_BRANCH =~ m{^[\w./-]+$} && $EDGE_BRANCH ne 'stable' );
{
	make_path( dirname($CHANNEL_FILE) );
	if ( open my $cf, '>', $CHANNEL_FILE ) {
		print $cf "channel=$CHANNEL\n";
		print $cf "edge-branch=$EDGE_BRANCH\n" if $EDGE_BRANCH ne '';
		print $cf "$_-ref=$REF{$_}\n" for grep { $REF{$_} ne '' } sort keys %REF;
		close $cf;
	}
}

my $PREV_GIT = ( read_file($MANIFEST) =~ /"git_folder"\s*:\s*"([^"]+)"/ ) ? $1 : '';
my ( $GIT, $GIT_WHY ) = git_folder();

# where flexicorp and pando are checked out: what was asked for; else the checkout
# this installer runs from (unless that is a temporary copy, as install-teitok.pl
# --upgrade makes); else the folder the previous run used; else next to TEITOK
sub git_folder {
	return ( abs_path( $o{'git-folder'} ) || $o{'git-folder'}, '--git-folder' ) if $o{'git-folder'};
	my $repo = dirname($HERE);    # .../flexicorp
	if ( -d "$repo/.git" && !$ENV{TEITOK_STACK_TEMP_COPY} ) {
		my $tmp = abs_path( File::Spec->tmpdir() ) || '/tmp';
		my $shallow = capture( cmdline( 'git', '-C', $repo, 'rev-parse', '--is-shallow-repository' ) ) eq 'true';
		my $in_tmp = grep { $_ && index( "$repo/", "$_/" ) == 0 } ( $tmp, '/tmp', '/var/tmp', '/private/tmp', '/private/var/folders' );
		return ( dirname($repo), 'the checkout this installer runs from' ) unless $shallow || $in_tmp;
	}
	return ( $PREV_GIT, "the previous run ($MANIFEST)" ) if $PREV_GIT && -d $PREV_GIT;
	return ( dirname( $D->{teitok_root} ), 'next to the TEITOK checkout' );
}
my $WEBU = $D->{web_user};
my $WEBG = $D->{web_group};
my $BUILD = ( $MAC ? '/var/tmp' : '/var/tmp' ) . "/teitok-stack-build";
my $CACHE = $MAC ? '/Library/Caches/teitok-stack' : '/var/cache/teitok-stack';
make_path( $BUILD, $CACHE );
my %manifest;

# ── system packages ─────────────────────────────────────────────────────────
sub pkg_install {
	my @pk = @_;
	return 1 unless @pk;
	if ( $PKG eq 'apt' ) { return run( "apt-get install " . join( ' ', @pk ), "DEBIAN_FRONTEND=noninteractive apt-get install -y -q " . join( ' ', @pk ), soft => 1 ); }
	if ( $PKG eq 'dnf' || $PKG eq 'yum' ) { return run( "$PKG install " . join( ' ', @pk ), "$PKG install -y " . join( ' ', @pk ), soft => 1 ); }
	if ( $PKG eq 'zypper' ) { return run( "zypper install " . join( ' ', @pk ), "zypper --non-interactive install " . join( ' ', @pk ), soft => 1 ); }
	if ( $PKG eq 'apk' ) { return run( "apk add " . join( ' ', @pk ), "apk add --no-cache " . join( ' ', @pk ), soft => 1 ); }
	if ( $PKG eq 'pacman' ) { return run( "pacman -S " . join( ' ', @pk ), "pacman -S --noconfirm --needed " . join( ' ', @pk ), soft => 1 ); }
	if ( $PKG eq 'brew' ) {
		my $bu = $SUDO_USER || capture("stat -f %Su /dev/console");
		fail("Homebrew needs a normal user: run this with sudo from your own account") if !$bu || $bu eq 'root';
		return run( "brew install " . join( ' ', @pk ), [ 'sudo', '-u', $bu, '-H', 'brew', 'install', @pk ], soft => 1 );
	}
	warn_("no supported package manager: install yourself: @pk");
	return 0;
}

sub python_ok {    # a python3 >= 3.10, as a path
	for my $p ( 'python3', 'python3.13', 'python3.12', 'python3.11', 'python3.10', '/opt/homebrew/bin/python3', '/usr/local/bin/python3' ) {
		my $path = capture("command -v $p") or next;
		my $v = capture("$path -c 'import sys; print(\"%d %d\" % sys.version_info[:2])'");
		my ( $maj, $min ) = split ' ', $v;
		return $path if $maj && $maj == 3 && $min >= 10;
	}
	return '';
}

sub rust_ok {
	for my $c ( 'cargo', '/opt/rust/cargo/bin/cargo', ( $ENV{HOME} ? "$ENV{HOME}/.cargo/bin/cargo" : () ) ) {
		my $path = capture("command -v $c") || ( -x $c ? $c : '' );
		next unless $path;
		# a rustup shim under /opt/rust needs RUSTUP_HOME to find its toolchain (as root, HOME is /root)
		my $pre = $path =~ m{^/opt/rust/} ? 'RUSTUP_HOME=/opt/rust/rustup CARGO_HOME=/opt/rust/cargo ' : '';
		my $rv = capture( $pre . q_( dirname($path) . '/rustc' ) . ' --version' );
		if ( $rv =~ /rustc (\d+)\.(\d+)/ && ( $1 > 1 || $2 >= 85 ) ) { return $path; }
	}
	return '';
}

# expat's header (xmlindexer needs it); on macOS it is part of the SDK as well as Homebrew's
sub expat_ok {
	my @inc = qw(/usr/include /usr/local/include /opt/homebrew/include /opt/homebrew/opt/expat/include /usr/local/opt/expat/include);
	if ($MAC) { my $sdk = capture('xcrun --show-sdk-path'); push @inc, "$sdk/usr/include" if $sdk ne ''; }
	return scalar grep { -f "$_/expat.h" } @inc;
}

# build tools already there (an upgrade): no package manager run
sub build_tools_ok {
	my $re2 = capture('pkg-config --exists re2 && echo y') eq 'y' || grep { -f "$_/re2/re2.h" } ( '/usr/include', '/usr/local/include', '/opt/homebrew/include' );
	return have('git') && have('make') && ( have('cmake') || have('cmake3') ) && ( have('c++') || have('g++') || have('clang++') )
		&& python_ok() ne '' && $re2 && ( !$want{fqs} || rust_ok() ne '' ) && ( !$want{xmlindexer} || expat_ok() );
}
if ( !$o{'no-deps'} && -f $MANIFEST && build_tools_ok() ) {
	step('System packages for building');
	say_("  compilers, cmake, RE2, expat, Python and Rust are there: no package installs\n");
} elsif ( !$o{'no-deps'} ) {
	step('System packages for building');
	my %pk = (
		apt    => [qw(git g++ make cmake pkg-config libre2-dev libexpat1-dev python3 python3-venv python3-dev curl ca-certificates sudo)],
		dnf    => [qw(git gcc-c++ make cmake pkgconf-pkg-config re2-devel expat-devel python3 python3-devel curl sudo)],
		yum    => [qw(git gcc-c++ make cmake3 pkgconfig re2-devel expat-devel python3 python3-devel curl sudo)],
		zypper => [qw(git gcc-c++ make cmake pkg-config re2-devel libexpat-devel python3 python3-devel curl sudo)],
		apk    => [qw(git g++ make cmake pkgconf re2-dev expat-dev python3 py3-pip curl sudo bash linux-headers)],
		pacman => [qw(git base-devel cmake re2 expat python curl sudo)],
		brew   => [qw(git cmake re2 expat pkg-config python@3.12)],
	);
	if ( $PKG eq 'dnf' ) {
		# RE2 on RHEL-likes lives in EPEL / CRB
		if ( -f '/etc/redhat-release' && read_file('/etc/redhat-release') !~ /Fedora/ ) {
			run( 'enable EPEL and CRB (RE2)', 'dnf install -y epel-release && (dnf config-manager --set-enabled crb || dnf config-manager --set-enabled powertools)', soft => 1 );
		}
	}
	pkg_install( @{ $pk{$PKG} || [] } ) if $pk{$PKG};
	if ( !python_ok() ) {
		say_("  python3 is older than 3.10: installing a newer one\n");
		pkg_install( $PKG eq 'apt' ? qw(python3.11 python3.11-venv) : $PKG =~ /dnf|yum/ ? qw(python3.11 python3.11-devel) : qw(python3) );
	}
	if ( $want{fqs} && !rust_ok() ) {
		say_("  Rust >= 1.85 not found: installing it with rustup into /opt/rust\n");
		make_path('/opt/rust');
		# The variables go to sh (the right side of the pipe), not to curl. rustup's own downloader tries
		# IPv6 first and can wait out the whole connect timeout on a server without IPv6 routing, so it
		# downloads through curl, over IPv4.
		my $rustup = "curl -4 -sSf https://sh.rustup.rs | env RUSTUP_USE_CURL=1 RUSTUP_HOME=/opt/rust/rustup CARGO_HOME=/opt/rust/cargo "
			. "sh -s -- -y --profile minimal --default-toolchain stable --no-modify-path";
		my $got = 0;
		for my $try ( 1 .. 3 ) {
			$got = run( "rustup (stable, minimal), attempt $try of 3", $rustup, soft => 1 ) and last;
			sleep 5 if $try < 3;
		}
		if ( !$got || !rust_ok() ) {
			# Only FQS needs Rust: do not stop the rest of the stack (TEITOK pages, flexicorp, pando) for it
			delete $want{fqs};
			warn_('Rust could not be installed (no connection to static.rust-lang.org / sh.rustup.rs?): FQS is skipped, the rest of the stack is installed.');
			warn_('Check the connection (curl -4 -sSI https://static.rust-lang.org; a proxy needs sudo -E), or install a Rust >= 1.85 (dnf/apt install rust cargo), then run: install-stack.pl --only fqs');
		}
	}
}
my $PY = python_ok() or fail('no python3 >= 3.10 found (flexicorp needs it)');
for my $t (qw(git make cmake)) { fail("$t not found; install it or drop --no-deps") if !have($t) && ( $t ne 'cmake' || $want{pando} ); }

# ── sources ─────────────────────────────────────────────────────────────────
sub owner_of { my $p = shift; my $u = getpwuid( ( stat($p) )[4] ); return $u // 'root'; }

sub git_in { my ( $dir, @a ) = @_; return capture( cmdline( 'git', '-C', $dir, @a ) ); }

# git pull --ff-only of an existing checkout, as its owner; says what it brought or why not
my %PULLED;    # checkout => "before -> after", for the summary
sub pull_checkout {
	my ( $name, $dir ) = @_;
	my $own = owner_of($dir);
	my $before = git_in( $dir, 'rev-parse', '--short', 'HEAD' );
	if ( $o{'no-pull'} ) { say_("  $name: using $dir as it is (--no-pull)\n"); return; }
	my $dirty = git_in( $dir, 'status', '--porcelain', '--untracked-files=no' );
	my $upstream = git_in( $dir, 'rev-parse', '--abbrev-ref', '--symbolic-full-name', '@{u}' );
	if ( $dirty ne '' ) {
		warn_("$dir has uncommitted changes: not pulling (commit or stash them to get updates); using it as it is");
		return;
	}
	if ( $upstream eq '' ) {
		warn_("$dir: the branch " . git_in( $dir, 'rev-parse', '--abbrev-ref', 'HEAD' ) . " tracks no remote branch: not pulling");
		return;
	}
	say_("  $name: git pull --ff-only from $upstream (as $own) ...\n");
	my $cmd = cmdline( as_user( $own, 'git', '-C', $dir, 'pull', '--ff-only', '-q' ) );
	logline("\$ $cmd\n");
	my $out = `$cmd 2>&1`;
	my $rc = $? >> 8;
	logline( $out // '' );
	my $after = git_in( $dir, 'rev-parse', '--short', 'HEAD' );
	if ($rc) {
		my ($why) = grep { /\S/ } reverse split /\n/, ( $out // '' );
		warn_( "git pull in $dir failed" . ( $why ? ": $why" : '' ) . "; using $before as it is" );
		my $url = git_in( $dir, 'remote', 'get-url', 'origin' );
		if ( $url =~ m{^(git@|ssh://)} ) {
			say_("    (an ssh remote: the pull runs as $own with $own\'s ~/.ssh; for a key with a passphrase\n"
				. "     pass your agent along: sudo --preserve-env=SSH_AUTH_SOCK perl $0 ...)\n");
		}
	} elsif ( $after ne $before ) {
		$PULLED{$name} = "$before -> $after";
		my $n = git_in( $dir, 'rev-list', '--count', "$before..$after" );
		say_("  $name: $n new commit" . ( $n == 1 ? '' : 's' ) . ": $before -> $after\n");
		say_("    $_\n") for grep { $_ ne '' } split /\n/, git_in( $dir, 'log', '--oneline', '--no-decorate', '-n', '8', "$before..$after" );
	} else {
		say_("  $name: up to date\n");
	}
}

# where a checkout is: its tag, or the nearest tag plus commits (v0.3.0-4-gabc1234), else the commit
sub describe { my $dir = shift; return git_in( $dir, 'describe', '--tags', '--always' ); }

# git fetch (with tags; branches deleted on the remote, such as a withdrawn `stable`, are dropped;
# tags are not pruned) as the checkout's owner; a failure is a warning, the checkout stays usable
sub fetch_checkout {
	my ( $name, $dir ) = @_;
	my $cmd = cmdline( as_user( owner_of($dir), 'git', '-C', $dir, 'fetch', '-q', '--prune', '--tags', 'origin' ) );
	logline("\$ $cmd\n");
	my $out = `$cmd 2>&1`;
	logline( $out // '' );
	return 1 unless $?;
	my ($why) = grep { /\S/ } reverse split /\n/, ( $out // '' );
	warn_( "git fetch in $dir failed" . ( $why ? ": $why" : '' ) );
	return 0;
}

# the branch a checkout follows when nothing pins it: the remote's default branch
sub default_branch {
	my $dir = shift;
	return $1 if git_in( $dir, 'symbolic-ref', '--short', 'refs/remotes/origin/HEAD' ) =~ m{^origin/(.+)$};
	for my $b (qw(main master)) { return $b if git_in( $dir, 'rev-parse', '--verify', '-q', "refs/remotes/origin/$b" ) ne ''; }
	return '';
}

# put a checkout on REF, as its owner: a branch is checked out and pulled (and followed from
# then on), a tag or commit is checked out detached. Not with local changes; going back to an
# older version is said (an older pando may not read the indexes a newer one built) and, on
# an interactive run, asked.
sub switch_checkout {
	my ( $name, $dir, $ref, $fresh ) = @_;
	my $own = owner_of($dir);
	my $before = describe($dir);
	my $head = git_in( $dir, 'rev-parse', 'HEAD' );
	my $on = git_in( $dir, 'rev-parse', '--abbrev-ref', 'HEAD' );
	my $is_branch = git_in( $dir, 'rev-parse', '--verify', '-q', "refs/remotes/origin/$ref" ) ne '';
	my $target = git_in( $dir, 'rev-parse', '--verify', '-q', $is_branch ? "refs/remotes/origin/$ref" : "$ref^{commit}" );
	if ( $target eq '' ) { warn_("$name: $dir has no branch or tag '$ref': using it as it is ($before)"); return; }
	return pull_checkout( $name, $dir ) if $is_branch && $on eq $ref;
	if ( !$is_branch && $target eq $head ) { say_("  $name: at $ref\n"); return; }
	if ( git_in( $dir, 'status', '--porcelain', '--untracked-files=no' ) ne '' ) {
		warn_("$dir has uncommitted changes: not switching to $ref (commit or stash them); using it as it is ($before)");
		return;
	}
	if ( !$fresh && !$is_branch && capture( cmdline( 'git', '-C', $dir, 'merge-base', '--is-ancestor', $target, $head ) . ' && echo y' ) eq 'y' ) {
		warn_("$name: $ref is older than $before: going back (indexes built by the newer version may need a rebuild)");
		if ( !yes( "  Go back from $before to $ref in $name?", 1 ) ) { say_("  $name: left at $before\n"); return; }
	}
	my @co = $is_branch ? ( 'checkout', '-q', $ref ) : ( 'checkout', '-q', '--detach', $target );
	if ( !run( "$name: check out $ref (as $own)", [ as_user( $own, 'git', '-C', $dir, @co ) ], soft => 1 ) ) {
		warn_("$name: git checkout $ref failed in $dir (see the log); using it as it is ($before)");
		return;
	}
	pull_checkout( $name, $dir ) if $is_branch;
	my $after = describe($dir);
	if ( $after ne $before ) { $PULLED{$name} = "$before -> $after"; say_("  $name: $before -> $after\n"); }
}

# bring a checkout to what this run wants. REF: a branch, tag or commit, or code that picks one
# after the fetch; '' = follow the branch it is on (edge; a checkout a stable run left on a tag
# goes back to the default branch); undef = leave it as it is (stable without a version for
# it). --no-pull leaves existing checkouts as they are.
sub sync_checkout {
	my ( $name, $dir, $ref, $fresh ) = @_;
	if ( $o{'no-pull'} && !$fresh ) { say_("  $name: using $dir as it is (--no-pull)\n"); return; }
	return if !defined $ref;
	if ( !ref $ref && $ref eq '' ) {
		return if $fresh;
		return pull_checkout( $name, $dir ) if git_in( $dir, 'rev-parse', '--abbrev-ref', 'HEAD' ) ne 'HEAD';
		fetch_checkout( $name, $dir );
		my $b = default_branch($dir);
		return switch_checkout( $name, $dir, $b ) if $b ne '';
		warn_("$name: $dir is on no branch and its remote names no default branch: using it as it is");
		return;
	}
	fetch_checkout( $name, $dir ) unless $fresh;
	$ref = $ref->($dir) if ref $ref;
	return if !defined $ref;
	return pull_checkout( $name, $dir ) if $ref eq '';
	switch_checkout( $name, $dir, $ref, $fresh );
}

my %AT;    # component => describe() of its checkout, for the manifest
sub checkout {
	my ( $name, $repo, $ref ) = @_;
	my $dir = "$GIT/$name";
	my $fresh = 0;
	if ( -d $dir && !-d "$dir/.git" ) {
		warn_("$dir exists but is not a git checkout: building it as it is");
	} elsif ( !-d $dir ) {
		make_path($GIT) unless -d $GIT;
		my $own = owner_of($GIT);
		run( "clone $repo into $dir (as $own)", [ as_user( $own, 'git', 'clone', '-q', $repo, $dir ) ] );
		$fresh = 1;
	}
	sync_checkout( $name, $dir, $ref, $fresh ) if -d "$dir/.git";
	my $commit = git_in( $dir, 'rev-parse', '--short', 'HEAD' );
	my $branch = git_in( $dir, 'rev-parse', '--abbrev-ref', 'HEAD' );
	my $dirty = git_in( $dir, 'status', '--porcelain', '--untracked-files=no' ) ne '' ? '-dirty' : '';
	$AT{$name} = describe($dir) . $dirty;
	say_( "  $name: $dir  (" . ( $branch eq 'HEAD' ? $AT{$name} : "$branch $commit$dirty" ) . ")\n" );
	return ( $dir, "$commit$dirty" );
}

# the branch the edge channel follows in this checkout: --edge-branch when given (or kept), else
# `dev` where the remote has it, else `main`
sub edge_branch_of {
	my $dir = shift;
	return $EDGE_BRANCH if $EDGE_BRANCH ne '';
	return git_in( $dir, 'rev-parse', '--verify', '-q', 'refs/remotes/origin/dev' ) ne '' ? 'dev' : 'main';
}

# what a component's checkout is put on: an explicit --X-ref (kept); else on edge the edge
# branch (a checkout on a branch of its own keeps following it; one detached, on `stable` (a
# fresh clone where that is the remote's default) or on main/master goes to the edge branch);
# on stable the remote's `stable` branch, checked out detached (so that a release moved back
# is followed too); a repository without one is left as it is
sub ref_for {
	my $c = shift;
	return $REF{$c} if $REF{$c} ne '';
	return sub {
		my $dir = shift;
		my $on = git_in( $dir, 'rev-parse', '--abbrev-ref', 'HEAD' );
		my $eb = edge_branch_of($dir);
		my $has = git_in( $dir, 'rev-parse', '--verify', '-q', "refs/remotes/origin/$eb" ) ne '';
		# not a branch of its own: detached, `stable`, or a usual edge branch (dev, main, master: so
		# that a changed --edge-branch, or a repository that got a `dev`, moves such checkouts along)
		my $usual = $on eq 'HEAD' || $on =~ /^(?:stable|dev|main|master)$/ || $on eq $eb;
		return $eb if $has && $usual;
		return '' if $on ne 'HEAD' && $on ne 'stable';    # a branch of its own (or no edge branch): followed as before
		my $b = default_branch($dir);                      # no edge branch in this repository
		return $b if $b ne '' && $b ne 'stable';
		warn_("$c: its repository has no branch $eb: left as it is (" . describe($dir) . ")");
		return undef;
	} if $CHANNEL eq 'edge';
	return sub {
		my $dir = shift;
		# `stable` while it exists (during the move to main = released it moves with main); then
		# `main` in a repository that develops on `dev`
		return 'origin/stable' if git_in( $dir, 'rev-parse', '--verify', '-q', 'refs/remotes/origin/stable' ) ne '';
		return 'origin/main' if git_in( $dir, 'rev-parse', '--verify', '-q', 'refs/remotes/origin/dev' ) ne ''
			&& git_in( $dir, 'rev-parse', '--verify', '-q', 'refs/remotes/origin/main' ) ne '';
		warn_("$c: its repository has no stable branch: left as it is (" . describe($dir) . ")");
		return undef;
	};
}

step('Sources');
say_("  git folder: $GIT  ($GIT_WHY)\n");
say_( "  channel: $CHANNEL  ($CHANNEL_WHY)" . ( $CHANNEL eq 'edge' ? ", following " . ( $EDGE_BRANCH ne '' ? $EDGE_BRANCH : 'dev where a repository has it, else main' ) : '' )
	. join( '', map { "; $_ at $REF{$_}" } grep { $REF{$_} ne '' } sort keys %REF ) . "\n" );
say_("    (--channel stable installs the released versions instead)\n") if $CHANNEL eq 'edge' && !defined $o{channel} && !defined $KEPT{channel};
if ( $PREV_GIT && $PREV_GIT ne $GIT ) {
	warn_( "the previous run built from $PREV_GIT, this one builds from $GIT: from now on the installed binaries come from $GIT"
		  . ( -d "$PREV_GIT/pando" || -d "$PREV_GIT/flexicorp" ? " (the checkouts in $PREV_GIT are no longer used; remove them or pass --git-folder $PREV_GIT)" : '' ) );
}
# `git -C` as root in someone else's checkout: tell git that is fine
system( 'git config --global --get-all safe.directory 2>/dev/null | grep -qx "\*" || git config --global --add safe.directory "*"' );
# TEITOK itself: pulled like the others (PHP: a pull is all it takes; its tools are rebuilt below)
my $TT = $D->{teitok_root};
$TT =~ s{/+$}{};
my $TT_COMMIT = '';
if ( $want{teitok} ) {
	if ( -d "$TT/.git" ) {
		pull_checkout( 'TEITOK', $TT );
		$TT_COMMIT = git_in( $TT, 'rev-parse', '--short', 'HEAD' ) . ( git_in( $TT, 'status', '--porcelain', '--untracked-files=no' ) ne '' ? '-dirty' : '' );
		say_( "  TEITOK: $TT  (" . git_in( $TT, 'rev-parse', '--abbrev-ref', 'HEAD' ) . " $TT_COMMIT)\n" );
	} else {
		warn_("$TT is not a git checkout: TEITOK is left as it is");
	}
}

# this installer as the flexicorp checkout has it before the pull (to notice a pull that updates it)
my $INSTALLER_IN_GIT = "$GIT/flexicorp/install/install-stack.pl";
my $INSTALLER_BEFORE = -f $INSTALLER_IN_GIT ? sha1_hex( read_file($INSTALLER_IN_GIT) ) : '';
my ( $FLEXI, $FLEXI_COMMIT ) = checkout( 'flexicorp', $o{'flexicorp-repo'}, ref_for('flexicorp') );
my ( $PANDO, $PANDO_COMMIT ) = ( '', '' );
( $PANDO, $PANDO_COMMIT ) = checkout( 'pando', $o{'pando-repo'}, ref_for('pando') ) if $want{pando} || $want{fqs};
# FQS: its own repository (it used to live in flexicorp's fqs/)
my ( $FQS, $FQS_COMMIT ) = ( '', '' );
( $FQS, $FQS_COMMIT ) = checkout( 'fqs', $o{'fqs-repo'}, ref_for('fqs') ) if $want{fqs} || $want{manatee};
# flexencoder and the pando adapter (flexicorp_pando/, built with pando): their own repository
# (they used to live in flexicorp)
my ( $FLEXENC, $FLEXENC_COMMIT ) = ( '', '' );
( $FLEXENC, $FLEXENC_COMMIT ) = checkout( 'flexencoder', $o{'flexencoder-repo'}, ref_for('flexencoder') )
	if $want{flexencoder} || $want{pando};
# flexitools-core (shared PHP of the tools' pages): optional, like xmlindexer
my ( $FLEXITOOLS, $FLEXITOOLS_COMMIT ) = ( '', '' );
if ( $want{flexitools} || $want{xmlindexer} ) {
	if ( -d "$GIT/flexitools-core/.git" || capture( 'GIT_TERMINAL_PROMPT=0 git ls-remote ' . q_( $o{'flexitools-repo'} ) . ' HEAD 2>/dev/null' ) ne '' ) {
		( $FLEXITOOLS, $FLEXITOOLS_COMMIT ) = checkout( 'flexitools-core', $o{'flexitools-repo'}, ref_for('flexitools') );
	} else {
		warn_("flexitools-core: $o{'flexitools-repo'} cannot be reached and there is no checkout in $GIT: left out (optional; the XML search page needs it)");
		$want{flexitools} = 0;
	}
}
# xmlindexer: optional. Not reachable (no checkout yet, and the repository does not answer): left out with a note
my ( $XMLIDX, $XMLIDX_COMMIT ) = ( '', '' );
if ( $want{xmlindexer} ) {
	if ( -d "$GIT/xmlindexer/.git" || capture( 'GIT_TERMINAL_PROMPT=0 git ls-remote ' . q_( $o{'xmlindexer-repo'} ) . ' HEAD 2>/dev/null' ) ne '' ) {
		( $XMLIDX, $XMLIDX_COMMIT ) = checkout( 'xmlindexer', $o{'xmlindexer-repo'}, ref_for('xmlindexer') );
	} else {
		warn_("xmlindexer: $o{'xmlindexer-repo'} cannot be reached and there is no checkout in $GIT: left out (optional)");
		$want{xmlindexer} = 0;
	}
}
# geomap (the atlas and area maps): installed where it is checked out next to the others, never cloned
my ( $GEOMAP, $GEOMAP_COMMIT ) = ( '', '' );
( $GEOMAP, $GEOMAP_COMMIT ) = checkout( 'geomap', '', ref_for('geomap') ) if $want{geomap} && -d "$GIT/geomap/.git";
my $FLEXI_VERSION = ( read_file("$FLEXI/pyproject.toml") =~ /^version\s*=\s*"([^"]+)"/m ) ? $1 : '?';

# the pull brought a new version of this installer: run that one instead (once). Only a
# change made by this pull counts: a checkout that merely differs from the copy running
# (an older checkout, a newer copy elsewhere) is not a reason to switch.
{
	my $new = $INSTALLER_IN_GIT;
	if ( !$o{'no-pull'} && !$ENV{TEITOK_STACK_REEXEC} && $INSTALLER_BEFORE ne '' && -f $new
		&& sha1_hex( read_file($new) ) ne $INSTALLER_BEFORE && sha1_hex( read_file($new) ) ne $ME_SHA ) {
		say_("\n  the pull updated this installer: restarting with the new version ($new)\n");
		$ENV{TEITOK_STACK_REEXEC} = 1;
		$ENV{TEITOK_STACK_CONFIRMED} = 1;
		$ENV{TEITOK_STACK_PULLED} = join( ';', map { "$_=$PULLED{$_}" } sort keys %PULLED );
		close $LOCKFH if $LOCKFH;    # the new run takes the lock
		close $LOGFH;
		my @args = grep { $_ ne '--no-pull' } @ORIG_ARGV;
		exec( $^X, $new, @args, '--no-pull', ( $o{'git-folder'} ? () : ( '--git-folder', $GIT ) ) ) or fail("cannot run $new: $!");
	}
}

# ── what changed since the last install ─────────────────────────────────────────
# Each component is rebuilt only when its sources differ from the ones it was last built
# from (a fingerprint of the git trees plus any uncommitted changes, kept in the manifest),
# or when what it installs is missing; --force rebuilds anyway.
my %OLD;
{
	my $s = read_file($MANIFEST);
	while ( $s =~ /"(\w+)"\s*:\s*\{([^{}]*)\}/g ) {
		my ( $c, $body ) = ( $1, $2 );
		my %h;
		$h{$1} = $2 while $body =~ /"(\w+)"\s*:\s*"([^"]*)"/g;
		$OLD{$c} = \%h;
	}
}
# fingerprint of some paths of a checkout: their committed trees, the uncommitted diff, and
# untracked files; '' when it cannot be told (then the component is always rebuilt)
sub source_print {
	my ( $repo, @paths ) = @_;
	return '' unless $repo && -d "$repo/.git";
	my @parts;
	for my $p (@paths) {
		my $t = git_in( $repo, 'rev-parse', $p eq '' ? 'HEAD^{tree}' : "HEAD:$p" );
		return '' if $t eq '';
		push @parts, "$p=$t";
	}
	my @scope = ( '--', map { $_ eq '' ? '.' : $_ } @paths );
	push @parts, sha1_hex( scalar `@{[ cmdline( 'git', '-C', $repo, 'diff', 'HEAD', '--binary', @scope ) ]} 2>/dev/null` // '' );
	for my $u ( sort split /\n/, git_in( $repo, 'ls-files', '--others', '--exclude-standard', @scope ) ) {
		push @parts, "$u:" . sha1_hex( read_file("$repo/$u") );
	}
	return sha1_hex( join( "\n", @parts ) );
}
# the FQS portal's projects: given (added to the remembered ones; '' forgets them), or the last run's
my @PORTALS = defined $o{portal} && $o{portal} eq '' ? () : grep { $_ ne '' } split /;/, $OLD{portal}{projects} // '';
for my $p ( split /,/, $o{portal} // '' ) {
	$p =~ s/^\s+|\s+$//g;
	next if $p eq '';
	$p = abs_path($p) // $p;
	push @PORTALS, $p unless grep { $_ eq $p } @PORTALS;
}
# the Manatee source tree for libfqs_manatee: given, or the one the last run used
my $MSRC = $o{'manatee-src'} // '';
$MSRC = abs_path($MSRC) // $MSRC if $MSRC ne '';
$MSRC = $OLD{manatee}{src} // '' if $MSRC eq '';
sub manatee_print {    # its configuration and its built library ('' when not built: always (re)build)
	my $d = shift;
	return '' unless $d ne '' && -f "$d/config.hh";
	my @st = stat("$d/src/.libs/libbuiltinmanatee.a");
	return sha1_hex( read_file("$d/config.hh") . ( @st ? "|$st[7]|$st[9]" : '|none' ) );
}
sub prints { my @p = @_; return ( grep { $_ eq '' } @p ) ? '' : sha1_hex( join( '+', "install-stack $VERSION", $PREFIX, @p ) ); }
my %SRC = (
	teitok      => prints( source_print( $TT, 'src' ) ),
	pando       => prints( source_print( $PANDO, '' ), source_print( $FLEXENC, 'flexicorp_pando' ) ),
	flexencoder => prints( source_print( $FLEXENC, 'flexencoder' ) ),
	flexicorp   => prints( source_print( $FLEXI, 'flexicorp', 'pyproject.toml' ), $D->{venv} ),
	pages       => prints( source_print( $FLEXI, 'teitok_modules' ), $D->{modules} || $D->{shared} ),
	fqs         => prints( source_print( $FQS, '' ) ),
	manatee     => prints( source_print( $FQS, 'manatee' ), manatee_print($MSRC), $MSRC ),
	portal      => @PORTALS ? prints( source_print( $FLEXI, 'teitok_modules/portal' ), join( ';', @PORTALS ) ) : '',
	flexitools  => $FLEXITOOLS ne '' ? prints( source_print( $FLEXITOOLS, 'teitok_modules' ), $D->{modules} || $D->{shared} ) : '',
	xmlindexer  => $XMLIDX ne '' ? prints( source_print( $XMLIDX, '' ), $D->{modules} || $D->{shared} ) : '',
	geomap      => $GEOMAP ne '' ? prints( source_print( $GEOMAP, 'teitok_modules' ), $D->{modules} || $D->{shared} ) : '',
);
my %FORCE;
if ( defined $o{force} ) {
	%FORCE = $o{force} eq '' ? map { $_ => 1 } qw(teitok flexicorp pages flexencoder pando fqs manatee portal flexitools xmlindexer geomap) : map { $_ => 1 } split /[,\s]+/, $o{force};
}
my ( %BUILT, @UNCHANGED );
# true (and says so) when a component can be left as it is
sub unchanged {
	my ( $c, $present ) = @_;
	return 0 if $FORCE{$c} || !$present || $SRC{$c} eq '';
	my $old = $OLD{$c} || {};
	return 0 unless ( $old->{source} // '' ) eq $SRC{$c};
	step( ( $c eq 'teitok' ? 'TEITOK tools' : $c ) . ': unchanged' );
	say_( "  same sources as its install of " . ( $old->{installed} // '?' ) . ( $old->{commit} ? " ($old->{commit})" : '' ) . ": skipped (--force $c rebuilds it)\n" );
	push @UNCHANGED, $c eq 'teitok' ? 'TEITOK tools' : $c;
	return 1;
}
my $LIBFP = $MAC ? "$PREFIX/lib/libflexicorp_pando.dylib" : "$PREFIX/lib/libflexicorp_pando.so";

sub fresh_dir { my $d = "$BUILD/" . shift; remove_tree($d) if -e $d; make_path($d); return $d; }
sub copy_tree {    # a clean copy of a source tree (no .git, build outputs, objects)
	my ( $from, $to ) = @_;
	make_path($to);
	run( '', "tar -C " . q_($from) . " --exclude=.git --exclude=target --exclude=build --exclude='build-*' --exclude='*.o' --exclude='*.d' --exclude='*.egg-info' --exclude=__pycache__ -cf - . | tar -C " . q_($to) . " -xf -" );
}
sub install_file {    # atomic: copy next to the target, then rename over it
	my ( $from, $to, $mode ) = @_;
	make_path( dirname($to) );
	my $tmp = "$to.new-$$";
	copy( $from, $tmp ) or fail("cannot write $tmp: $!");
	chmod( $mode // 0755, $tmp );
	rename( $tmp, $to ) or fail("cannot replace $to: $!");
}

# ── pando + libflexicorp_pando (one CMake build) ───────────────────────────────
# ── TEITOK's own tools (as install-teitok.pl builds them) ──────────────────────
# tt-xpath (tualign, XPath search, the API) plus, for the time being, tt-cwb-encode / tt-cwb-xidx so
# that existing set-ups keep working as before (flexencoder is replacing them: to be phased out).
# Not tt-cqp (phased out: too slow), neotag (flexipipe's flexitag) or xpathquery (unused)
my @TT_TOOLS = qw(tt-xpath tt-cwb-encode tt-cwb-xidx);
if ( $want{teitok} && -d "$TT/src" && !unchanged( 'teitok', !grep { !-x "$PREFIX/bin/$_" } @TT_TOOLS ) ) {
	step('TEITOK tools');
	my $b = fresh_dir('teitok-src');
	copy_tree( "$TT/src", $b );
	my $cxx = have('g++') ? 'g++' : 'c++';
	my $n = 0;
	for my $t (@TT_TOOLS) {
		next unless -f "$b/$t.cpp";
		if ( run( "build $t", [ $cxx, '-std=c++11', '-O2', '-o', $t, "$t.cpp", 'pugixml.cpp', 'functions-c11.cpp' ], cwd => $b, soft => 1 ) ) {
			install_file( "$b/$t", "$PREFIX/bin/$t", 0755 );
			$n++;
		} else {
			warn_("building $t failed (see the log): the installed one is kept");
		}
	}
	say_( "  installed: $n of " . scalar(@TT_TOOLS) . ' ' . ( @TT_TOOLS == 1 ? 'tool' : 'tools' ) . " into $PREFIX/bin\n" );
	$manifest{teitok} = { commit => $TT_COMMIT, checkout => $TT_COMMIT, source => $SRC{teitok} } if $n == @TT_TOOLS;
	$BUILT{teitok} = 1 if $n;
	remove_tree($b);
} elsif ( $want{teitok} && $TT_COMMIT ne '' && !$BUILT{teitok} ) {
	# tools unchanged, but the checkout (PHP) may be newer: recorded as "checkout" ("commit" is the
	# one the tools were built from)
	$manifest{teitok} = { %{ $OLD{teitok} || {} }, checkout => $TT_COMMIT };
}

if ( $want{pando} && !unchanged( 'pando', -x "$PREFIX/bin/pando-index" && -e $LIBFP ) ) {
	step('Pando and libflexicorp_pando');
	my $b = fresh_dir('pando');
	my @args = ( "-DPANDO_DIR=$PANDO", '-DCMAKE_BUILD_TYPE=Release', '-DPANDO_USE_RE2=ON', '-DBUILD_TESTING=OFF' );
	if ($MAC) { my $bp = capture('brew --prefix') || '/opt/homebrew'; push @args, "-DCMAKE_PREFIX_PATH=$bp"; }
	my $cmake = have('cmake3') && !have('cmake') ? 'cmake3' : 'cmake';
	run( 'configure (cmake, RE2 required)', [ $cmake, '-S', "$FLEXENC/flexicorp_pando", '-B', $b, @args ] );
	my $jobs = capture('nproc') || capture('sysctl -n hw.ncpu') || 2;
	run( "build (make -j$jobs; a few minutes)", [ $cmake, '--build', $b, '-j', $jobs, '--target', qw(flexicorp_pando flexicorp-pando pando pando-index pando-check pando-server) ] );
	# install into a staging prefix, then move each file into place (atomic per file)
	my $stage = fresh_dir('pando-stage');
	run( 'install (staging)', [ $cmake, '--install', $b, '--prefix', $stage ] );
	for my $f ( split /\n/, capture( 'cd ' . q_($stage) . ' && find . -type f -o -type l' ) ) {
		$f =~ s{^\./}{};
		next if $f =~ m{^lib/.*\.a$} || $f =~ m{^include/};    # static dialect libraries, headers: not needed at run time
		install_file( "$stage/$f", "$PREFIX/$f", ( $f =~ m{^bin/} ? 0755 : 0644 ) );
	}
	run( 'ldconfig', 'ldconfig', soft => 1 ) if !$MAC && have('ldconfig');
	my $v = capture( q_("$PREFIX/bin/pando-index") . ' --version' );
	say_("  installed: $v\n");
	$manifest{pando} = { version => $v, commit => $PANDO_COMMIT, source => $SRC{pando} };
	$BUILT{pando} = 1;
	remove_tree( $b, $stage );
}

# ── flexencoder ────────────────────────────────────────────────────────────
if ( $want{flexencoder} && !unchanged( 'flexencoder', -x "$PREFIX/bin/flexencoder" ) ) {
	step('flexencoder');
	my $b = fresh_dir('flexencoder');
	copy_tree( "$FLEXENC/flexencoder", $b );    # never reuses objects from the checkout
	my $jobs = capture('nproc') || capture('sysctl -n hw.ncpu') || 2;
	run( 'build (make)', [ 'make', '-s', '-j', $jobs, '-f', 'Makefile.flexencoder', 'BINDIR=.' ], cwd => $b );
	install_file( "$b/flexencoder", "$PREFIX/bin/flexencoder", 0755 );
	my $usage = capture( q_("$PREFIX/bin/flexencoder") . ' --help 2>&1' );
	fail('the installed flexencoder does not accept --output-pando') if $usage !~ /--output-pando/;
	say_("  installed: $PREFIX/bin/flexencoder\n");
	$manifest{flexencoder} = { commit => $FLEXENC_COMMIT, source => $SRC{flexencoder} };
	$BUILT{flexencoder} = 1;
	remove_tree($b);
}

# ── flexicorp (Python, in TEITOK's venv, as the web user) ────────────────────
if ( $want{flexicorp} && !unchanged( 'flexicorp', -x "$D->{venv}/bin/python"
		&& capture( cmdline( "$D->{venv}/bin/python", '-c', 'import flexicorp; print("ok")' ) ) eq 'ok' ) ) {
	step('flexicorp (Python package in the TEITOK venv)');
	my $venv = $D->{venv};
	if ( !-x "$venv/bin/python" ) {
		make_path( dirname($venv) );
		run( "create venv $venv (as $WEBU)", [ as_user( $WEBU, $PY, '-m', 'venv', $venv ) ] );
	} else {
		# a venv that was ever touched with sudo pip has root-owned files: give it back
		my $bad = capture( 'find ' . q_($venv) . ' ! -user ' . q_($WEBU) . ' -print -quit' );
		if ( $bad ne '' ) { run( "give $venv back to $WEBU", [ 'chown', '-R', "$WEBU:$WEBG", $venv ] ); }
		for my $left ( glob("$venv/lib/python*/site-packages/~*") ) { remove_tree($left); say_("  removed pip leftover $left\n"); }
	}
	my $vpy = capture( q_("$venv/bin/python") . ' -c "import sys; print(sys.version_info[1])"' );
	fail("the venv $venv has Python 3.$vpy; flexicorp needs 3.10 or newer (move it aside and re-run to recreate it)") if $vpy ne '' && $vpy < 10;
	my $src = fresh_dir('flexicorp-src');
	copy_tree( $FLEXI, $src );
	remove_tree( map { "$src/$_" } qw(git tmp dev tests examples data Old) );
	my $whl = fresh_dir('flexicorp-wheel');
	run( 'build the wheel', [ "$venv/bin/python", '-m', 'pip', 'wheel', '--no-deps', '--no-cache-dir', '-q', '-w', $whl, $src ] );
	my ($wf) = glob("$whl/flexicorp-*.whl");
	fail('no wheel was built') unless $wf;
	run( '', [ 'chmod', '-R', 'a+rX', $whl ] );
	run( "install it (as $WEBU)", [ as_user( $WEBU, "$venv/bin/python", '-m', 'pip', 'install', '--no-deps', '--force-reinstall', '--no-cache-dir', '-q', $wf ) ],
		env => { HOME => ( getpwnam($WEBU) )[7] || '/tmp' } );
	my $chk = capture( cmdline( as_user( $WEBU, "$venv/bin/python", '-c', 'import flexicorp.cli,inspect; print("ok" if "reindex_staging" in inspect.getsource(flexicorp.cli) else "old")' ) ) );
	fail("flexicorp does not import in $venv as $WEBU") if $chk eq '';
	say_("  installed: flexicorp $FLEXI_VERSION ($FLEXI_COMMIT) into $venv\n");
	$manifest{flexicorp} = { version => $FLEXI_VERSION, commit => $FLEXI_COMMIT, venv => $venv, source => $SRC{flexicorp} };
	$BUILT{flexicorp} = 1;
	remove_tree( $src, $whl );
}

# An existing TEITOK that reads a modules layer but has none set up: say how (its configuration is not changed here)
if ( $want{pages} && !$D->{modules} && read_file( ( $D->{teitok_root} // '' ) . '/common/Sources/settings.php' ) =~ /TT_MODULES/ ) {
	warn_('This TEITOK can read a modules layer (TT_MODULES: outside the web root, apart from the shared project, for every TEITOK on the server), but none is set up, so the pages go into the shared project.');
	warn_('To use it: create a folder (e.g. /usr/local/share/teitok/modules, owned by the web user), add "SetEnv TT_MODULES <folder>" to teitok/.htaccess (nginx: fastcgi_param TT_MODULES <folder>;), then run this installer again with --modules <folder>.');
}

# ── TEITOK pages (shared project) ───────────────────────────────────────────────
if ( $want{pages} && !unchanged( 'pages', -f ( $D->{modules} || $D->{shared} ) . '/Sources/flexicorp.php' ) ) {
	step( 'flexicorp pages for TEITOK (' . ( $D->{modules} ? 'modules layer' : 'shared project' ) . ')' );
	my $ui = "$FLEXI/teitok_modules/install-teitok-ui.pl";
	fail("$ui not found") unless -f $ui;
	# the modules layer is install-level: owned by the installing user, not writable by the web server (no --user);
	# the shared project is then only looked in for older copies that would hide the installed pages
	my $out = $D->{modules}
		? `perl $ui --modules @{[q_($D->{modules})]} --shared @{[q_($D->{shared})]} 2>&1`
		: `perl $ui --shared @{[q_($D->{shared})]} --user @{[q_($WEBU)]} 2>&1`;
	say_( map { "  $_\n" } split /\n/, $out );
	fail('installing the TEITOK pages failed') if $?;
	$manifest{pages} = { version => $FLEXI_VERSION, commit => $FLEXI_COMMIT, source => $SRC{pages} };
	$BUILT{pages} = 1;
}

# ── flexitools-core pages (optional): the shared PHP other tools' pages need ──────────
if ( $want{flexitools} && $FLEXITOOLS ne '' && !unchanged( 'flexitools', -f ( $D->{modules} || $D->{shared} ) . '/Sources/flexitools-jobs.php' ) ) {
	step( 'flexitools shared pages for TEITOK (' . ( $D->{modules} ? 'modules layer' : 'shared project' ) . ')' );
	my $fi = "$FLEXITOOLS/teitok_modules/install-flexitools.pl";
	fail("$fi not found") unless -f $fi;
	my $out = $D->{modules}
		? `perl @{[q_($fi)]} --modules @{[q_($D->{modules})]} --shared @{[q_($D->{shared})]} 2>&1`
		: `perl @{[q_($fi)]} --shared @{[q_($D->{shared})]} --user @{[q_($WEBU)]} 2>&1`;
	say_( map { "  $_\n" } split /\n/, $out );
	fail('installing the flexitools pages failed') if $?;
	$manifest{flexitools} = { commit => $FLEXITOOLS_COMMIT, source => $SRC{flexitools} };
	$BUILT{flexitools} = 1;
}

# ── xmlindexer (optional): the program, then its TEITOK pages ────────────────────
if ( $want{xmlindexer} && $XMLIDX ne '' && !unchanged( 'xmlindexer', -x "$PREFIX/bin/xmlindexer" && -f ( $D->{modules} || $D->{shared} ) . '/Sources/xmlindexer.php' ) ) {
	step('xmlindexer');
	my @missing = grep { !have($_) } qw(cmake c++);
	push @missing, 'expat (expat.h)' unless expat_ok();
	if (@missing) {
		warn_( 'xmlindexer: not built, missing: ' . join( ', ', @missing ) . ' (Debian/Ubuntu: apt install cmake g++ libexpat1-dev; macOS: brew install cmake expat). TEITOK works without it' );
		$BUILT{xmlindexer} = 0;
	} else {
		my $b = fresh_dir('xmlindexer');
		copy_tree( $XMLIDX, $b );    # never reuses objects from the checkout
		my $jobs = capture('nproc') || capture('sysctl -n hw.ncpu') || 2;
		run( 'configure (cmake)', [ 'cmake', '-S', '.', '-B', 'build', '-DCMAKE_BUILD_TYPE=Release' ], cwd => $b );
		run( 'build', [ 'cmake', '--build', 'build', '-j', $jobs ], cwd => $b );
		install_file( "$b/build/xmlindexer", "$PREFIX/bin/xmlindexer", 0755 );
		my $v = capture( q_("$PREFIX/bin/xmlindexer") . ' version 2>&1' );
		fail('the installed xmlindexer does not answer "xmlindexer version"') if $v !~ /xmlindexer\s+\d/;
		say_("  installed: $PREFIX/bin/xmlindexer ($v)\n");
		# its TEITOK pages (the XML search), by its own installer, into the modules layer or the shared project
		my $xi = "$XMLIDX/teitok_modules/install-xmlindexer.pl";
		if ( -f $xi ) {
			my $out = $D->{modules}
				? `perl @{[q_($xi)]} --modules @{[q_($D->{modules})]} --shared @{[q_($D->{shared})]} 2>&1`
				: `perl @{[q_($xi)]} --shared @{[q_($D->{shared})]} --user @{[q_($WEBU)]} 2>&1`;
			say_( map { "  $_\n" } split /\n/, $out );
			warn_('installing the xmlindexer pages failed') if $?;
		}
		$manifest{xmlindexer} = { commit => $XMLIDX_COMMIT, source => $SRC{xmlindexer} };
		$BUILT{xmlindexer} = 1;
	}
}

# ── geomap pages (only where geomap is checked out in the git folder) ───────────
if ( $want{geomap} && $GEOMAP ne '' && !unchanged( 'geomap', -f ( $D->{modules} || $D->{shared} ) . '/Sources/areamap.php' ) ) {
	step( 'geomap pages for TEITOK (' . ( $D->{modules} ? 'modules layer' : 'shared project' ) . ')' );
	my $gi = "$GEOMAP/teitok_modules/install-geomap.pl";
	fail("$gi not found") unless -f $gi;
	my $out = $D->{modules}
		? `perl @{[q_($gi)]} --modules @{[q_($D->{modules})]} --shared @{[q_($D->{shared})]} 2>&1`
		: `perl @{[q_($gi)]} --shared @{[q_($D->{shared})]} --user @{[q_($WEBU)]} 2>&1`;
	say_( map { "  $_\n" } split /\n/, $out );
	fail('installing the geomap pages failed') if $?;
	$manifest{geomap} = { commit => $GEOMAP_COMMIT, source => $SRC{geomap} };
	$BUILT{geomap} = 1;
}

# ── FQS portal (optional: only into the projects given with --portal) ───────────────
if ( $want{portal} && @PORTALS && !unchanged( 'portal', !grep { !-f "$_/Sources/fqsportal.php" } @PORTALS ) ) {
	step('FQS portal (' . scalar(@PORTALS) . ' project' . ( @PORTALS > 1 ? 's' : '' ) . ')');
	my $pi = "$FLEXI/teitok_modules/portal/install-portal.pl";
	fail("$pi not found") unless -f $pi;
	my $all_ok = 1;
	for my $p (@PORTALS) {
		my $out = `perl @{[q_($pi)]} --project @{[q_($p)]} --shared @{[q_($D->{shared})]} --user @{[q_($WEBU)]} 2>&1`;
		my $rc = $? >> 8;
		say_( map { "  $_\n" } split /\n/, $out );
		if ( $rc == 3 ) {
			warn_("$p has a Sources/startup.php of its own: the portal is on once it calls fqp_startup() (see above)");
			$all_ok = 0;
		} elsif ( $rc != 0 ) {
			warn_("installing the FQS portal into $p failed (see above)");
			$all_ok = 0;
		}
	}
	# a portal still waiting for its hook is tried again on the next run (no source kept)
	$manifest{portal} = { projects => join( ';', @PORTALS ), commit => $FLEXI_COMMIT, source => $all_ok ? $SRC{portal} : '' };
	$BUILT{portal} = 1 if $all_ok;
} elsif ( defined $o{portal} && !@PORTALS ) {
	$manifest{portal} = { projects => '' };
}

# ── FQS ────────────────────────────────────────────────────────────────────
sub env_set {    # set KEY=value in an env file only when the key is not set yet
	my ( $file, $key, $val ) = @_;
	my $s = read_file($file);
	return 0 if $s =~ /^\s*\Q$key\E=/m;
	open my $fh, '>>', $file or return 0;
	print $fh "\n" if $s ne '' && $s !~ /\n$/;
	print $fh "$key=$val\n";
	close $fh;
	return 1;
}
sub env_dedupe_secret {    # several FQS_SECRET= lines: keep the last (the one systemd and sh use)
	my $file = shift;
	my @l = split /\n/, read_file($file), -1;
	my @idx = grep { $l[$_] =~ /^\s*FQS_SECRET=/ } 0 .. $#l;
	return 0 if @idx < 2;
	my %drop = map { $_ => 1 } @idx[ 0 .. $#idx - 1 ];
	open my $fh, '>', "$file.new-$$" or return 0;
	print $fh join( "\n", map { $l[$_] } grep { !$drop{$_} } 0 .. $#l );
	close $fh;
	chmod 0640, "$file.new-$$";
	my ( $u, $g ) = ( stat($file) )[ 4, 5 ];
	chown $u, $g, "$file.new-$$";
	rename "$file.new-$$", $file;
	return scalar(@idx) - 1;
}

# ── restarting FQS without cancelling reindex jobs ────────────────────────────────
my $RESTART_PENDING = "$PREFIX/share/teitok-stack/fqs-restart-pending";
my ( $RESTARTED, $POSTPONED ) = ( 0, '' );
sub fqs_running {
	return $INIT eq 'systemd' ? capture('systemctl is-active fqs') eq 'active'
		: $MAC ? capture('launchctl print system/org.teitok.fqs') ne ''
		: capture('pgrep -x fqs') ne '';
}
# reindex jobs FQS is running now (a restart would cancel them; queued ones survive it)
sub fqs_jobs_running {
	my $j = capture('curl -sf -m 5 "http://127.0.0.1:8787/reindex/jobs?status=running&limit=100"');
	my $n = () = $j =~ /"job_id"/g;
	return $n;
}
# the running FQS's process id ('' when none), to tell a restart from an FQS that kept running
sub fqs_pid {
	if ( $INIT eq 'systemd' ) { my $p = capture('systemctl show -p MainPID --value fqs'); return $p && $p ne '0' ? $p : ''; }
	if ($MAC) { my ($p) = capture('launchctl print system/org.teitok.fqs') =~ /\bpid = (\d+)/; return $p // ''; }
	return ( split /\n/, capture('pgrep -xo fqs') )[0] // '';
}
sub fqs_wait_health {
	for ( 1 .. 30 ) { return 1 if capture('curl -sf -m 2 http://127.0.0.1:8787/health') ne ''; sleep 1; }
	return 0;
}
# restart a running FQS now, or postpone it while reindex jobs run (the next run does it)
sub fqs_restart {
	my $why = shift;
	return 0 unless fqs_running();
	if ( my $n = fqs_jobs_running() ) {
		my $later = !$o{q} && -t STDIN ? !yes( "FQS is running $n reindex job(s); restart now anyway (they are cancelled)?", 0 ) : 1;
		if ($later) {
			$POSTPONED = $why;
			if ( open my $fh, '>', $RESTART_PENDING ) { print $fh "$why\n"; close $fh; }
			warn_("FQS runs $n reindex job(s): its restart ($why) is postponed; the next run of this installer (or a restart by hand) does it");
			return 0;
		}
	}
	step("Restart FQS ($why)");
	my $before = fqs_pid();
	my $done;
	if ( $INIT eq 'systemd' ) { $done = run( 'systemctl restart fqs', 'systemctl daemon-reload && systemctl restart fqs', soft => 1 ); }
	elsif ($MAC) { $done = run( 'launchctl kickstart -k system/org.teitok.fqs', 'launchctl kickstart -k system/org.teitok.fqs', soft => 1 ); }
	elsif ( -x "$PREFIX/sbin/teitok-fqs" ) { $done = run( "$PREFIX/sbin/teitok-fqs restart", [ "$PREFIX/sbin/teitok-fqs", 'restart' ], soft => 1 ); }
	else { warn_('FQS runs, but not through a start script this installer knows: restart it yourself'); $done = 0; }
	my $up = $done && fqs_wait_health();
	my $after = fqs_pid();
	# a restart that did not happen (the command failed, or the old process kept running) must not
	# look like one: the new files would only be loaded at the next restart
	if ( $done && $before ne '' && $after eq $before ) {
		warn_("FQS was not restarted (still process $before): restart it by hand (" . ( $INIT eq 'systemd' ? 'sudo systemctl restart fqs' : 'the FQS start script' ) . "); until then it runs the old files");
		$done = 0;
	} elsif ( !$done ) {
		warn_("restarting FQS failed (see the log): restart it by hand; until then it runs the old files") if $INIT ne '' && ( $INIT eq 'systemd' || $MAC || -x "$PREFIX/sbin/teitok-fqs" );
	} else {
		$up ? say_("  FQS is up again (process $after)\n") : warn_("FQS did not answer on 127.0.0.1:8787 within 30 s (see /var/log/fqs/)");
	}
	if ($done) {
		unlink $RESTART_PENDING;
		$RESTARTED = 1;
	} elsif ( open my $fh, '>', $RESTART_PENDING ) {   # the next run tries again
		print $fh "$why\n";
		close $fh;
	}
	return $done;
}

if ( $want{fqs} && !unchanged( 'fqs', -x "$PREFIX/bin/fqs" ) ) {
	step('FQS (query / reindex service)');
	my $cargo = rust_ok() or fail('Rust >= 1.85 (cargo) not found; drop --no-deps or install rustup');
	my $src = fresh_dir('fqs-src');
	copy_tree( $FQS, $src );
	my %renv = ( CARGO_TARGET_DIR => "$CACHE/fqs-target", PATH => dirname($cargo) . ":$ENV{PATH}",
		# the copy has no .git: tell FQS's build stamp (build.rs) which commit it is
		FQS_BUILD_COMMIT => $FQS_COMMIT, FQS_BUILD_DATE => git_in( $FQS, 'log', '-1', '--format=%cs' ) );
	if ( $cargo =~ m{^/opt/rust/} ) { $renv{RUSTUP_HOME} = '/opt/rust/rustup'; $renv{CARGO_HOME} = '/opt/rust/cargo'; }
	# --locked when the checkout has a Cargo.lock (reproducible dependency versions)
	( -f "$src/Cargo.lock" && run( 'build (cargo build --release --locked; several minutes the first time)', [ $cargo, 'build', '--release', '--locked', '-q' ], cwd => $src, env => \%renv, soft => 1 ) )
		or run( 'build (cargo build --release; several minutes the first time)', [ $cargo, 'build', '--release', '-q' ], cwd => $src, env => \%renv );
	make_path("$src/target/release");
	copy( "$CACHE/fqs-target/release/fqs", "$src/target/release/fqs" ) or fail("no fqs binary built: $!");
	chmod 0755, "$src/target/release/fqs";
	my $was_running = $INIT eq 'systemd' ? capture('systemctl is-active fqs') eq 'active' : capture('pgrep -x fqs') ne '';
	my $envf = '/etc/fqs/fqs.env';
	if ( !$MAC ) {
		my @a = ( 'bash', "$src/install.sh", '--skip-build', '--user', $WEBU, '--group', $WEBG, '--web-user', $WEBU,
			'--teitok-venv', $D->{venv}, '--scan-root', $D->{teitok_dir}, '--prefix', $PREFIX );
		push @a, '--no-systemd' if $INIT ne 'systemd';
		push @a, '--no-start';
		run( "install (fqs/install.sh, service user $WEBU)", \@a );
	} else {
		# macOS: same layout as install.sh, launchd instead of systemd
		make_path( "$PREFIX/share/fqs/admin", '/usr/local/etc/fqs', '/usr/local/var/fqs', '/usr/local/var/log/fqs' );
		install_file( "$src/target/release/fqs", "$PREFIX/bin/fqs", 0755 );
		install_file( "$src/admin/$_", "$PREFIX/share/fqs/admin/$_", 0644 ) for qw(index.html admin.css app.js);
		$envf = '/usr/local/etc/fqs/fqs.env';
		if ( !-f $envf ) { copy( "$src/deploy/fqs.env.example", $envf ); }
		if ( read_file($envf) !~ /^\s*FQS_SECRET=\S/m ) {
			my $sec = capture('openssl rand -hex 32');
			my $s = read_file($envf); $s =~ s/^\s*FQS_SECRET=.*$/FQS_SECRET=$sec/m or $s .= "\nFQS_SECRET=$sec\n";
			open my $fh, '>', $envf; print $fh $s; close $fh;
		}
		if ( !-f '/usr/local/etc/fqs/fqs.json' ) {
			open my $fh, '>', '/usr/local/etc/fqs/fqs.json';
			print $fh qq({\n  "db_path": "/usr/local/var/fqs/fqs.db",\n  "scan_roots": [ "$D->{teitok_dir}" ]\n}\n);
			close $fh;
		}
		run( '', [ 'chown', '-R', "$WEBU:$WEBG", '/usr/local/var/fqs', '/usr/local/var/log/fqs' ] );
		chmod 0640, $envf; chown 0, scalar( getgrnam($WEBG) ), $envf;
	}
	# settings the service needs, only when not set already
	env_set( $envf, 'PYTHON_BIN', "$D->{venv}/bin/python" ) and say_("  $envf: PYTHON_BIN added\n");
	my $lib = $MAC ? "$PREFIX/lib/libflexicorp_pando.dylib" : "$PREFIX/lib/libflexicorp_pando.so";
	env_set( $envf, 'FLEXICORP_PANDO_LIB', $lib ) and say_("  $envf: FLEXICORP_PANDO_LIB added\n") if -f $lib;
	env_set( $envf, 'PATH', "$PREFIX/bin:/usr/local/bin:/usr/bin:/bin" ) and say_("  $envf: PATH added (flexencoder, pando-index)\n");
	my $n = env_dedupe_secret($envf);
	warn_("$envf had $n extra FQS_SECRET line(s); kept the last one (the one in use)") if $n;
	frontend_access( "$PREFIX/bin/fqs", $WEBU, $WEBG ) unless $o{'no-frontends'};

	# start / restart
	my $start = "$PREFIX/sbin/teitok-fqs";
	if ( $INIT eq 'systemd' ) {
		# an FQS started by hand (not by systemd) holds the port: stop it first
		if ( !$was_running && capture('pgrep -x fqs') ne '' ) {
			if ( $o{q} || !-t STDIN || yes( 'An FQS process not managed by systemd is running; stop it so fqs.service can start?', 1 ) ) {
				run( 'stop the FQS started outside systemd', 'pkill -x fqs; sleep 2', soft => 1 );
			}
		}
		if ($was_running) {
			run( 'systemctl daemon-reload, enable fqs', 'systemctl daemon-reload && systemctl enable -q fqs' );
			fqs_restart('new FQS');
		} else {
			run( 'start fqs.service', 'systemctl daemon-reload && systemctl enable -q fqs && systemctl restart fqs' );
		}
	} elsif ($MAC) {
		my $plist = '/Library/LaunchDaemons/org.teitok.fqs.plist';
		open my $fh, '>', $plist or fail("cannot write $plist");
		print $fh <<"PLIST";
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>Label</key><string>org.teitok.fqs</string>
  <key>UserName</key><string>$WEBU</string>
  <key>ProgramArguments</key><array>
    <string>/bin/sh</string><string>-c</string>
    <string>set -a; . $envf; set +a; exec $PREFIX/bin/fqs serve --host 127.0.0.1 --port 8787 --enable-admin-http --admin-bind 127.0.0.1:8790 --admin-dir $PREFIX/share/fqs/admin --activity-log /usr/local/var/log/fqs/activity.jsonl</string>
  </array>
  <key>WorkingDirectory</key><string>/usr/local/var/fqs</string>
  <key>EnvironmentVariables</key><dict><key>FQS_DB_PATH</key><string>/usr/local/var/fqs/fqs.db</string></dict>
  <key>RunAtLoad</key><true/><key>KeepAlive</key><true/>
  <key>StandardErrorPath</key><string>/usr/local/var/log/fqs/fqs.log</string>
</dict></plist>
PLIST
		close $fh;
		if ( $was_running && fqs_jobs_running() ) { fqs_restart('new FQS'); }    # postponed while jobs run
		else { run( 'reload launchd job org.teitok.fqs', "launchctl bootout system/org.teitok.fqs 2>/dev/null; launchctl bootstrap system $plist" ); $RESTARTED = 1; }
	} else {
		# no init system (containers): a start script; the container entrypoint (or you) runs it
		make_path( dirname($start) );
		open my $fh, '>', $start or fail("cannot write $start");
		print $fh <<"SH";
#!/bin/sh
# Start / restart FQS without systemd (written by install-stack.pl).
#   $start [start|stop|restart]
cmd=\${1:-restart}
if [ "\$cmd" != start ]; then pkill -x fqs 2>/dev/null; sleep 1; fi
[ "\$cmd" = stop ] && exit 0
mkdir -p /var/log/fqs && chown $WEBU:$WEBG /var/log/fqs
cd /var/lib/fqs || exit 1
exec_as() { if command -v runuser >/dev/null 2>&1; then runuser -u $WEBU -- "\$@"; else su -s /bin/sh $WEBU -c "\$*"; fi; }
set -a; . $envf; set +a
umask 0002
exec_as $PREFIX/bin/fqs serve --host 127.0.0.1 --port 8787 --enable-admin-http --admin-bind 127.0.0.1:8790 \\
	--admin-dir $PREFIX/share/fqs/admin --activity-log /var/log/fqs/activity.jsonl >>/var/log/fqs/fqs.log 2>&1 &
echo "fqs started (log /var/log/fqs/fqs.log)"
SH
		close $fh;
		chmod 0755, $start;
		if ($was_running) { fqs_restart('new FQS'); }
		else { run( 'start FQS (no systemd: ' . $start . ')', [$start] ); }
	}
	if ( !$POSTPONED ) {
		fqs_wait_health() ? say_("  FQS is up: http://127.0.0.1:8787/health\n") : warn_("FQS did not answer on 127.0.0.1:8787 within 30 s (see /var/log/fqs/)");
		unlink $RESTART_PENDING;
	}
	my $fv = capture( q_("$PREFIX/bin/fqs") . ' --version' );
	$manifest{fqs} = { version => $fv, commit => $FQS_COMMIT, init => $INIT, source => $SRC{fqs} };
	$BUILT{fqs} = 1;
	remove_tree($src);
}

# ── native Manatee for FQS (libfqs_manatee), where a Manatee source tree is known ─────────────
# Built, tested in an FQS worker and installed by fqs/manatee/install-lib.sh; FQS runs it in worker
# processes (a crash in Manatee ends a worker, not FQS). Without a tree: nothing (most TEITOK
# installations have no Manatee), unless FQS is set up for it, then a reminder.
my $MLIB = "$PREFIX/lib/libfqs_manatee." . ( $MAC ? 'dylib' : 'so' );
if ( $want{manatee} && $MSRC eq '' ) {
	my $envf = $MAC ? '/usr/local/etc/fqs/fqs.env' : '/etc/fqs/fqs.env';
	warn_("$envf sets FQS_MANATEE_LIB, but no Manatee source tree is known: pass --manatee-src DIR once, so that the library is rebuilt with FQS")
		if read_file($envf) =~ /^\s*FQS_MANATEE_LIB=/m;
} elsif ( $want{manatee} && !-f "$MSRC/config.hh" ) {
	warn_("$MSRC is not a configured manatee-open tree (no config.hh): native Manatee left as it is");
} elsif ( $want{manatee} && !-x "$PREFIX/bin/fqs" ) {
	warn_("native Manatee needs FQS installed first (component fqs)");
} elsif ( $want{manatee} && !unchanged( 'manatee', -e $MLIB ) ) {
	step('native Manatee for FQS (libfqs_manatee)');
	if ( !-f "$MSRC/src/.libs/libbuiltinmanatee.a" ) {    # its owner builds it (not root-owned objects in the tree)
		run( "build Manatee's library in $MSRC (as " . owner_of($MSRC) . '; a few minutes)',
			[ as_user( owner_of($MSRC), 'sh', '-c', 'for d in hat-trie fsa3 finlib corp concord query src; do [ -d "$0/$d" ] && make -s -C "$0/$d" || exit 1; done', $MSRC ) ], soft => 1 );
	}
	if ( run( "build, test and install (Manatee from $MSRC)", [ 'sh', "$FQS/manatee/install-lib.sh", '--manatee-src', $MSRC, '--prefix', $PREFIX ], soft => 1 ) ) {
		say_("  installed: $MLIB\n");
		$manifest{manatee} = { src => $MSRC, commit => $FQS_COMMIT, source => $SRC{manatee} };
		$BUILT{manatee} = 1;
		fqs_restart('new libfqs_manatee') if fqs_running();
	} else {
		warn_("building libfqs_manatee failed (see the log): the installed one is kept");
	}
}

# FQS loads libflexicorp_pando: a new one only counts after a restart
if ( $BUILT{pando} && !$BUILT{fqs} && -x "$PREFIX/bin/fqs" ) {
	fqs_restart('new libflexicorp_pando');
}
# a restart an earlier run postponed (reindex jobs were running then)
if ( -f $RESTART_PENDING && !$RESTARTED && !$POSTPONED ) {
	my $why = read_file($RESTART_PENDING);
	chomp $why;
	if ( !fqs_running() ) { unlink $RESTART_PENDING; }    # it loads the new files when it starts
	else { fqs_restart( $why || 'new files' ); }
}

# ── pando-server services (systemd) ─────────────────────────────────────────────
# Other programs run pando-server as their own service (KonText's pando-server.service); this
# installer does not start them, but a new pando-server only counts after their restart. On every
# run: a unit that runs this installer's binary and whose process still runs the replaced file
# (/proc/PID/exe "… (deleted)": files are replaced by rename) is restarted; a unit that runs
# another copy gets a warning with the override that makes it use this one.
sub pando_server_units {
	my @names = grep { /\.service$/ } map { ( split ' ', $_ )[0] // '' }
		split /\n/, capture('systemctl list-units --type=service --all --no-legend --plain');
	return () unless @names;
	my @units;
	for my $blk ( split /\n\n/, capture( 'systemctl show -p Id -p ExecStart -p MainPID -p ActiveState ' . join( ' ', map { q_($_) } @names ) ) ) {
		my %u = map { /^(\w+)=(.*)$/ ? ( $1, $2 ) : () } split /\n/, $blk;
		my ($path) = ( $u{ExecStart} // '' ) =~ /path=(\S+)/;
		next unless $path && $path =~ m{(?:^|/)pando-server$};
		my ($argv) = $u{ExecStart} =~ /argv\[\]=(.*?) ;/;
		push @units, { id => $u{Id}, path => $path, argv => $argv // $path, pid => $u{MainPID} // 0, active => ( $u{ActiveState} // '' ) eq 'active' };
	}
	return @units;
}
if ( $INIT eq 'systemd' && -x "$PREFIX/bin/pando-server" ) {
	my $ours = "$PREFIX/bin/pando-server";
	for my $u ( pando_server_units() ) {
		if ( $u->{path} ne $ours ) {
			( my $args = $u->{argv} ) =~ s/^\S+\s*//;
			warn_( "$u->{id} runs $u->{path}, not this installer's $ours: it does not get pando's updates. "
				. "To use this one: sudo systemctl edit $u->{id}, add\n      [Service]\n      ExecStart=\n      ExecStart=$ours $args\n"
				. "    then sudo systemctl restart $u->{id}" );
			next;
		}
		next unless $u->{active} && $u->{pid} && $u->{pid} ne '0';
		my $exe = readlink("/proc/$u->{pid}/exe");
		if ( !defined $exe ) {
			warn_("could not check $u->{id} (process $u->{pid}; run the installer as root): if pando was updated, restart it (sudo systemctl restart $u->{id})") if $BUILT{pando};
			next;
		}
		next unless $exe =~ / \(deleted\)$/;    # it runs the installed file
		step("Restart $u->{id} (new pando-server)");
		my $done = run( "systemctl restart $u->{id}", [ 'systemctl', 'restart', $u->{id} ], soft => 1 );
		my $pid = capture( 'systemctl show -p MainPID --value ' . q_( $u->{id} ) );
		if ( $done && $pid && $pid ne '0' && $pid ne $u->{pid} && capture( 'systemctl is-active ' . q_( $u->{id} ) ) eq 'active' ) {
			say_("  $u->{id} runs the new pando-server (process $pid)\n");
		} else {
			warn_("$u->{id} was not restarted: restart it by hand (sudo systemctl restart $u->{id}); until then it runs the old pando-server");
		}
	}
}

# ── restarts from fqsadmin (systemd) ───────────────────────────────────────────────
# FQS runs as an unprivileged user with NoNewPrivileges, so it cannot run `systemctl
# restart` itself. For each unit fqsadmin may restart (FQS itself; KonText when
# kontext.service is on this machine) a root-owned path unit watches a file in
# /var/lib/fqs/restart that only the FQS user may write; writing it makes systemd restart
# that one unit. Which units can be restarted is decided here, not by FQS. Runs on every
# install (it only changes something when a unit or the FQS user is new).
sub write_if_changed {
	my ( $f, $text ) = @_;
	return 0 if -f $f && read_file($f) eq $text;
	open my $fh, '>', "$f.new-$$" or return warn_("cannot write $f: $!") && 0;
	print $fh $text;
	close $fh;
	chmod 0644, "$f.new-$$";
	rename "$f.new-$$", $f;
	return 1;
}
sub restart_triggers {
	my ($user) = @_;
	my $svc = capture('systemctl show -p User --value fqs.service');
	$user = $svc if $svc ne '' && defined getpwnam($svc);
	my $uid = getpwnam($user);
	return warn_("restart triggers: no user $user") unless defined $uid;
	my @units = ('fqs');
	push @units, 'kontext'
		if !$o{'no-frontends'} && capture('systemctl list-unit-files --no-legend kontext.service') =~ /^kontext\.service/m;
	my $dir = '/var/lib/fqs/restart';
	return unless -d dirname($dir);
	make_path($dir) unless -d $dir;
	chmod 0755, $dir;
	my $changed = write_if_changed( '/etc/systemd/system/fqs-restart@.service',
		"# written by install-stack.pl: restarts %i.service when FQS asks for it (fqs-restart-%i.path)\n"
		. "[Unit]\nDescription=Restart %i.service on request from FQS (fqsadmin)\n\n"
		. "[Service]\nType=oneshot\nExecStart=/bin/systemctl restart %i.service\n" );
	for my $u (@units) {
		my $f = "$dir/$u";
		# only touch the file when needed: a change of owner or mode counts as a restart request
		if ( !-f $f ) { open my $fh, '>', $f; close $fh; }
		my @st = stat($f);
		chown $uid, 0, $f if $st[4] != $uid;
		chmod 0644, $f if ( $st[2] & 07777 ) != 0644;
		$changed += write_if_changed( "/etc/systemd/system/fqs-restart-$u.path",
			"# written by install-stack.pl: FQS writes $f to restart $u.service\n"
			. "[Unit]\nDescription=Restart requests from FQS for $u.service\n\n"
			. "[Path]\nPathModified=$f\nUnit=fqs-restart\@$u.service\n\n[Install]\nWantedBy=multi-user.target\n" );
	}
	run( '', 'systemctl daemon-reload', soft => 1 ) if $changed;
	my @new;
	for my $u (@units) {
		next if capture("systemctl is-active fqs-restart-$u.path") eq 'active';
		run( '', "systemctl enable --now -q fqs-restart-$u.path", soft => 1 )
			or ( warn_("could not enable fqs-restart-$u.path: fqsadmin cannot restart $u") && next );
		push @new, $u;
	}
	say_( "  fqsadmin can restart: " . join( ', ', map { $_ eq 'fqs' ? 'FQS' : $_ eq 'kontext' ? 'KonText' : $_ } @new )
		. " (systemd: fqs-restart-<unit>.path, $dir)\n" ) if @new;
}
if ( $want{fqs} && $INIT eq 'systemd' && -x "$PREFIX/bin/fqs" ) {
	restart_triggers($WEBU);
}

# ── TEITOK settings: only add what is missing ─────────────────────────────────
if ( $o{'fqs-admin'} ) {
	step('TEITOK settings');
	my $sf = "$D->{shared}/Resources/settings.xml";
	if ( eval { require XML::LibXML; 1 } && -f $sf ) {
		my $doc = XML::LibXML->load_xml( location => $sf );
		my ($root) = $doc->documentElement;
		my ($fx) = $root->findnodes('./flexicorp');
		if ( !$fx ) { $fx = $doc->createElement('flexicorp'); $root->appendChild($fx); $root->appendText("\n"); }
		if ( ( $fx->getAttribute('fqs_admin_users') // '' ) eq '' ) {
			$fx->setAttribute( 'fqs_admin_users', $o{'fqs-admin'} );
			copy( $sf, "$sf.before-stack-$STAMP" );
			my $tmp = "$sf.new-$$";
			$doc->toFile($tmp);
			my ( $u, $g ) = ( stat($sf) )[ 4, 5 ];
			chown $u, $g, $tmp; chmod 0664, $tmp;
			rename $tmp, $sf;
			say_("  flexicorp/fqs_admin_users = $o{'fqs-admin'} (backup: settings.xml.before-stack-$STAMP)\n");
		} else { say_("  flexicorp/fqs_admin_users already set: left as is\n"); }
	} else { warn_("XML::LibXML not available: set flexicorp/fqs_admin_users in $sf yourself"); }
}

# ── manifest ──────────────────────────────────────────────────────────────
{
	my $mf = $MANIFEST;
	make_path( dirname($mf) );
	my %old;
	my $s = read_file($mf);
	while ( $s =~ /"(\w+)"\s*:\s*\{([^{}]*)\}/g ) { $old{$1} = $2; }
	open my $fh, '>', "$mf.new-$$" or fail("cannot write $mf");
	print $fh "{\n  \"installer\": \"install-stack.pl $VERSION\",\n  \"updated\": \"" . strftime( '%Y-%m-%dT%H:%M:%S%z', localtime ) . "\",\n";
	print $fh "  \"teitok_root\": \"$D->{teitok_root}\",\n  \"shared\": \"$D->{shared}\",\n  \"modules\": \"@{[ $D->{modules} // '' ]}\",\n  \"web_user\": \"$WEBU\",\n  \"git_folder\": \"$GIT\",\n  \"channel\": \"$CHANNEL\",\n  \"components\": {\n";
	my @parts;
	for my $c (qw(teitok flexicorp pages flexencoder pando fqs manatee portal flexitools xmlindexer geomap)) {
		if ( $manifest{$c} ) {
			my $m = $manifest{$c};
			my %e = ( %$m, installed => $m->{installed} // $STAMP );
			push @parts, "    \"$c\": {" . join( ', ', map { my $v = $e{$_} // ''; $v =~ s/"/'/g; "\"$_\": \"$v\"" } sort keys %e ) . "}";
		} elsif ( $old{$c} ) { push @parts, "    \"$c\": {$old{$c}}"; }
	}
	# where each checkout stood (a tag on stable): after the components, as a flat object
	$AT{teitok} = $TT_COMMIT ne '' ? describe($TT) : '';
	my @at = map { "\"$_\": \"$AT{$_}\"" } grep { ( $AT{$_} // '' ) ne '' } qw(teitok flexicorp pando fqs flexencoder flexitools-core xmlindexer geomap);
	print $fh join( ",\n", @parts ), "\n  },\n  \"checkouts\": {" . join( ', ', @at ) . "}\n}\n";
	close $fh;
	rename "$mf.new-$$", $mf;
}

# a restart of this script after the pull updated it: the pulls the first part did
if ( my $p = $ENV{TEITOK_STACK_PULLED} ) {
	for ( split /;/, $p ) { my ( $n, $v ) = split /=/, $_, 2; $PULLED{$n} //= $v if $n; }
}
# ── automatic updates: a nightly run with --cron ─────────────────────────────────
# Offered once on an interactive run (the answer is kept); --auto-update / --no-auto-update
# set or remove it without asking.
my $AUTO_FILE = "$PREFIX/share/teitok-stack/auto-update";
my $AUTO_UNIT = '/etc/systemd/system/teitok-stack-update';
my $AUTO_CRON = '/etc/cron.d/teitok-stack';
my $AUTO_PLIST = '/Library/LaunchDaemons/org.teitok.stack-update.plist';
my $AUTO_NOTE = '';
sub auto_update_remove {
	if ( -f "$AUTO_UNIT.timer" ) {
		run( 'remove teitok-stack-update.timer', 'systemctl disable --now teitok-stack-update.timer', soft => 1 );
		unlink "$AUTO_UNIT.timer", "$AUTO_UNIT.service";
		run( '', 'systemctl daemon-reload', soft => 1 );
	}
	unlink $AUTO_CRON if -f $AUTO_CRON;
	if ( -f $AUTO_PLIST ) { run( '', "launchctl bootout system/org.teitok.stack-update", soft => 1 ); unlink $AUTO_PLIST; }
}
sub auto_update_install {
	my $at = shift;
	my ( $hh, $mm ) = $at =~ /^(\d{1,2}):(\d{2})$/ ? ( $1 + 0, $2 + 0 ) : ( 2, 0 );
	$hh = 2 if $hh > 23; $mm = 0 if $mm > 59;
	my $hm = sprintf( '%02d:%02d', $hh, $mm );
	# the installer in the flexicorp checkout (a copy elsewhere may be temporary), with the
	# folders of this run
	my $inst = "$GIT/flexicorp/install/install-stack.pl";
	$inst = $ME unless -f $inst;
	my @args = ( '--cron', '--git-folder', $GIT, '--prefix', $PREFIX );
	push @args, '--teitok-root', $D->{teitok_root}, '--shared', $D->{shared} if $o{'teitok-root'} || $o{shared};
	my $cmd = join( ' ', map { q_($_) } ( '/usr/bin/env', 'perl', $inst, @args ) );
	auto_update_remove();
	my $how;
	if ( $INIT eq 'systemd' ) {
		open my $sv, '>', "$AUTO_UNIT.service" or fail("cannot write $AUTO_UNIT.service");
		print $sv "[Unit]\nDescription=TEITOK stack update (install-stack.pl --cron)\nAfter=network-online.target\nWants=network-online.target\n\n"
			. "[Service]\nType=oneshot\nExecStart=$cmd\n";
		close $sv;
		open my $tm, '>', "$AUTO_UNIT.timer" or fail("cannot write $AUTO_UNIT.timer");
		print $tm "[Unit]\nDescription=Nightly TEITOK stack update\n\n[Timer]\nOnCalendar=*-*-* $hm:00\nRandomizedDelaySec=10min\nPersistent=true\n\n"
			. "[Install]\nWantedBy=timers.target\n";
		close $tm;
		run( 'enable teitok-stack-update.timer', 'systemctl daemon-reload && systemctl enable --now teitok-stack-update.timer' );
		$how = "systemd timer teitok-stack-update.timer (output: journalctl -u teitok-stack-update)";
	} elsif ($MAC) {
		open my $fh, '>', $AUTO_PLIST or fail("cannot write $AUTO_PLIST");
		my $pargs = join( '', map { "<string>$_</string>" } ( '/usr/bin/perl', $inst, @args ) );
		print $fh qq(<?xml version="1.0" encoding="UTF-8"?>\n<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">\n)
			. qq(<plist version="1.0"><dict><key>Label</key><string>org.teitok.stack-update</string>)
			. qq(<key>ProgramArguments</key><array>$pargs</array>)
			. qq(<key>StartCalendarInterval</key><dict><key>Hour</key><integer>$hh</integer><key>Minute</key><integer>$mm</integer></dict>)
			. qq(<key>StandardOutPath</key><string>/Library/Logs/teitok-install/auto-update.log</string></dict></plist>\n);
		close $fh;
		run( 'load launchd job org.teitok.stack-update', "launchctl bootstrap system $AUTO_PLIST" );
		$how = "launchd job org.teitok.stack-update";
	} elsif ( -d '/etc/cron.d' ) {
		open my $fh, '>', $AUTO_CRON or fail("cannot write $AUTO_CRON");
		print $fh "# Nightly TEITOK stack update (written by install-stack.pl; remove with --no-auto-update)\n"
			. "PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin\n$mm $hh * * * root $cmd\n";
		close $fh;
		chmod 0644, $AUTO_CRON;
		$how = "$AUTO_CRON (cron mails what it reports to root)";
		warn_("no cron daemon seems to run here: $AUTO_CRON only works once one does") if capture('pgrep -x cron || pgrep -x crond') eq '';
	} else {
		warn_("no systemd, launchd or /etc/cron.d here: add a nightly '$cmd' to your scheduler yourself");
		return;
	}
	if ( open my $af, '>', $AUTO_FILE ) { print $af "$hm\n"; close $af; }
	$AUTO_NOTE = "nightly update at $hm: $how";
	say_("  $AUTO_NOTE\n");
}
if ( !$CRON ) {
	if ( $o{'no-auto-update'} ) {
		step('Automatic updates');
		auto_update_remove();
		if ( open my $af, '>', $AUTO_FILE ) { print $af "no\n"; close $af; }
		say_("  no nightly update (removed if there was one)\n");
	} elsif ( defined $o{'auto-update'} ) {
		step('Automatic updates');
		auto_update_install( $o{'auto-update'} );
	} elsif ( !-f $AUTO_FILE && !$o{q} && -t STDIN ) {
		step('Automatic updates');
		say_("  A nightly run of this installer (with --cron) pulls TEITOK, flexicorp and pando and\n"
			. "  rebuilds what changed; it reports only when something happened.\n");
		if ( yes( 'Set up automatic nightly updates?', 1 ) ) {
			my $at = ask( 'At what time (HH:MM)?', '02:00' );
			auto_update_install($at);
		} else {
			if ( open my $af, '>', $AUTO_FILE ) { print $af "no\n"; close $af; }
			say_("  no automatic updates (not asked again; --auto-update sets them up later)\n");
		}
	}
}

step('Done');
my @built = grep { $BUILT{$_} } qw(teitok flexicorp pages flexencoder pando fqs portal flexitools xmlindexer geomap);
say_( "  installed: " . ( @built ? join( ', ', @built ) : 'nothing to rebuild' ) . "\n" );
say_( "  unchanged: " . join( ', ', @UNCHANGED ) . "\n" ) if @UNCHANGED;
say_( "  updated by the pull: " . join( ', ', map { "$_ ($PULLED{$_})" } sort keys %PULLED )
	. ( $PULLED{TEITOK} ? "  (TEITOK's pages are PHP: in use right away)" : '' ) . "\n" ) if %PULLED;
say_( "  FQS restart postponed (reindex jobs running): $POSTPONED\n" ) if $POSTPONED;
say_("  automatic updates: $AUTO_NOTE\n") if $AUTO_NOTE;
say_("  log: $LOG\n");
if ($CRON) {
	# unattended: silent when there is nothing to report, else a short summary (cron mails it)
	if ( !@built && !%PULLED && !@WARNINGS && !$RESTARTED && !$POSTPONED ) {
		close $LOGFH;
		unlink $LOG;
		exit 0;
	}
	print "TEITOK stack update on " . ( capture('hostname') || 'this server' ) . " ($STAMP)\n";
	print "  updated by the pull: " . join( ', ', map { "$_ ($PULLED{$_})" } sort keys %PULLED ) . "\n" if %PULLED;
	print "  rebuilt and installed: " . ( @built ? join( ', ', @built ) : 'nothing' ) . "\n";
	print "  FQS restarted\n" if $RESTARTED;
	print "  FQS restart postponed (reindex jobs running): $POSTPONED\n" if $POSTPONED;
	print "  warning: $_\n" for @WARNINGS;
	print "  log: $LOG\n";
}
if ( !@built && !$o{'no-check'} ) {
	say_("  nothing changed: checks skipped (--check runs them)\n");
} elsif ( !$o{'no-check'} && -f "$HERE/check-stack.pl" ) {
	step('Checks');
	system( 'perl', "$HERE/check-stack.pl", '--shared', $D->{shared}, '--web-user', $WEBU, '--prefix', $PREFIX );
	exit( $? >> 8 );
}
exit 0;
