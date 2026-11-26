<?php
/**
 * fc_stack_check.php — the admin's check of what this project's queries run on (index.php?action=flexicorp
 * &act=stackcheck). Never part of a query: it reports, for the programs flexicorp runs (fc_bin.php), the path,
 * where the path came from and the build the program reports; for each kind of request the route it takes
 * (the local programs, or FQS); and, for a query typed in, the path pando takes and its time.
 *
 * The routes, as flexicorp has them (fc_engine.php, flexicorp.php's FQS routing), per engine:
 *   pando  search and pairs: FQS /query when FQS serves the corpus with pando, else flexicorp-pando here,
 *          a process per request (pando only when there is no flexicorp-pando: pairs without fragments);
 *          programs (statistics, frequencies, documents): FQS when it lists the corpus, else pando here
 *   CWB    search: FQS /query when FQS serves the corpus with cqp; frequencies and the search without
 *          such an FQS: the flexicorp program with cqp here, on this project's CWB index (FQS has no /run for cqp)
 *   Manatee search: FQS /query (only through FQS)
 * Which engines FQS has for the corpus comes from its catalogue row (`GET /corpora`). An engine the
 * corpus does not have is shown as not used (–), not as an error: a CWB corpus without a pando index is fine.
 */

require_once __DIR__ . '/fc_teitok_env.php';
require_once __DIR__ . '/fc_pando_run.php';
require_once __DIR__ . '/fc_fqs_catalog.php';   // the engines of FQS's catalogue row

if ( ! function_exists( 'tt_fc_stack_check' ) ) {
	/** The report: array( 'programs' => …, 'fqs' => …, 'routes' => …, 'query' => … ). */
	function tt_fc_stack_check( $root, $query = '' ) {
		tt_fc_cache_drop( $root );   // a check asks FQS now, not what was kept (fc_shortcache.php)
		$out = array( 'programs' => array(), 'routes' => array() );
		foreach ( array( 'flexicorp-pando', 'pando', 'pando-index' ) as $name ) {
			list( $path, $source ) = tt_fc_bin_path( $name );
			$p = array( 'name' => $name, 'path' => $path, 'source' => $source, 'problem' => '' );
			if ( ! is_file( $path ) ) $p['problem'] = 'no file there';
			elseif ( ! is_executable( $path ) ) $p['problem'] = 'not executable';
			elseif ( ! tt_fc_env_runs_here( $path ) ) $p['problem'] = 'built for another system';
			else {
				$p['built'] = gmdate( 'Y-m-d H:i', (int) filemtime( $path ) ) . ' UTC';
				$v = trim( (string) shell_exec( escapeshellarg( $path ) . ' --version 2>&1' ) );
				$j = json_decode( $v, true );
				if ( is_array( $j ) ) {   // flexicorp-pando: the adapter's build and the pando it links
					$p['version'] = 'pando ' . ( $j['build_string'] ?? '?' ) . '; adapter ' . ( $j['adapter']['build'] ?? 'older than --version' );
					$p['pando_commit'] = (string) ( $j['commit'] ?? '' );
				} else {
					$p['version'] = $v !== '' ? strtok( $v, "\n" ) : '(no --version)';
					if ( preg_match( '/-g([0-9a-f]{7,})/', $v, $m ) ) $p['pando_commit'] = $m[1];
				}
				if ( strpos( (string) $p['version'], '-dirty' ) !== false )
					$p['note'] = 'built from a checkout with uncommitted changes';
			}
			$out['programs'][ $name ] = $p;
		}
		// the same pando in every program?
		$commits = array();
		foreach ( $out['programs'] as $p ) if ( ! empty( $p['pando_commit'] ) ) $commits[ $p['name'] ] = $p['pando_commit'];
		$short = array_unique( array_map( function ( $c ) { return substr( $c, 0, 7 ); }, $commits ) );
		$out['same_pando'] = count( $short ) <= 1;

		$index = tt_fc_env_pando_index_dir( $root );
		$out['index'] = array( 'path' => $index, 'ok' => is_file( "$index/corpus.info" ),
			'xidx' => is_dir( dirname( $index ) . '/xidx' ) || is_dir( rtrim( $root, '/' ) . '/xidx' ) );
		// flexencoder's run id in the xidx and in the index: the xidx is used only when they are the same
		// (flexencoder_build_id.hpp; the adapter's xidx_matches_index), as the adapter looks for it
		$xdir = is_file( rtrim( $root, '/' ) . '/xidx/tokens.bin' ) ? rtrim( $root, '/' ) . '/xidx' : dirname( $index ) . '/xidx';
		$xid = is_file( "$xdir/build.id" ) ? trim( (string) strtok( (string) file_get_contents( "$xdir/build.id" ), "\n" ) ) : '';
		$iid = '';
		foreach ( array( "$index/corpus.info", "$index/current/corpus.info" ) as $ci ) {
			if ( ! is_file( $ci ) ) continue;
			if ( preg_match( '/^build_id=(.*)$/m', (string) file_get_contents( $ci ), $m ) ) $iid = trim( $m[1] );
			break;
		}
		$out['index']['xidx_build'] = $xid;
		$out['index']['index_build'] = $iid;
		$out['index']['xidx_matches'] = ! $out['index']['xidx'] || ( $xid === '' && $iid === '' ) || $xid === $iid;
		$route = tt_fc_pando_route( $root );
		list( $fqsUrl, $fqsFrom ) = tt_fc_fqs_url_info();
		$fqsId = tt_fc_fqs_corpus_id( $root );
		// the engines FQS has for this corpus, from its catalogue row
		$engines = array();
		$fqsAnswers = false;
		if ( $fqsUrl !== '' && $fqsId !== '' ) {
			$r = tt_fc_http_json( 'GET', $fqsUrl . '/corpora?include_noncurrent=true&q=' . rawurlencode( $fqsId ), null,
				function_exists( 'tt_fqs_bearer_headers' ) ? tt_fqs_bearer_headers( 'admin', 'teitok-lens', 60 ) : array(), 5 );
			$fqsAnswers = isset( $r['data']['corpora'] );
			foreach ( (array) ( $r['data']['corpora'] ?? array() ) as $c ) {
				if ( is_array( $c ) && (string) ( $c['id'] ?? '' ) === $fqsId ) { $engines = tt_flexicorp_fqs_row_engines( $c ); break; }
			}
		}
		$out['fqs'] = array( 'url' => $fqsUrl, 'from' => $fqsFrom, 'corpus' => $fqsId, 'answers' => $fqsAnswers,
			'serves' => $route['via'] === 'fqs', 'engines' => $engines );
		$fqsPando = in_array( 'pando', $engines, true );
		$fqsCqp = in_array( 'cqp', $engines, true );
		$fqsAt = 'FQS at ' . $fqsUrl . ' (corpus ' . $fqsId . ')';
		// this project's own CWB index (TEITOK's <cqp corpus> in cqp/), for the routes that run cqp here
		$cqpReg = rtrim( $root, '/' ) . '/cqp';
		$cqpHere = is_dir( $cqpReg ) && count( (array) glob( "$cqpReg/*" ) ) > 0;
		$out['cqp'] = array( 'registry' => $cqpReg, 'here' => $cqpHere );
		$fp = $out['programs']['flexicorp-pando'];
		$pp = $out['programs']['pando'];
		$hasPando = $fqsPando || $out['index']['ok'];
		$out['index']['needed'] = ! $fqsPando;   // FQS has its own copy of the index
		$out['index']['state'] = $out['index']['ok'] ? true : ( ( $fqsPando || ! $hasPando && ( $fqsCqp || $cqpHere ) ) ? null : false );
		$routes = array();
		// pando
		if ( $fqsPando ) {
			$routes[] = array( 'what' => 'search, pando (concordance, `with … ::` pairs)', 'via' => "$fqsAt, engine pando", 'ok' => true );
		} elseif ( $out['index']['ok'] ) {
			$routes[] = array( 'what' => 'search, pando (concordance)', 'via' => 'flexicorp-pando here, a process per request',
				'ok' => $fp['problem'] === '' );
			$routes[] = array( 'what' => '`with … ::` searches (pairs)',
				'via' => $fp['problem'] === '' ? 'flexicorp-pando here, a process per request'
					: 'pando here, a process per request (no flexicorp-pando: pairs without XML fragments)',
				'ok' => $fp['problem'] === '' || $pp['problem'] === '' );
		} else {
			$routes[] = array( 'what' => 'search, pando', 'via' => 'not available: no pando index here, and FQS has no pando for this corpus',
				'ok' => ( $fqsCqp || $cqpHere ) ? null : false );
		}
		if ( $route['via'] === 'fqs' ) {
			$routes[] = array( 'what' => 'documents', 'via' => $fqsAt, 'ok' => true );
			$routes[] = array( 'what' => 'statistics, frequencies (pando programs)',
				'via' => $fqsPando ? $fqsAt . ', engine pando' : 'not used: FQS has no pando for this corpus', 'ok' => $fqsPando ? true : null );
		} else {
			$routes[] = array( 'what' => 'statistics, frequencies, documents (pando)',
				'via' => $route['via'] === 'local' ? 'pando here, a process per request' : 'none: ' . $route['why'],
				'ok' => $route['via'] === 'local' ? true : ( ( $fqsCqp || $cqpHere ) ? null : false ) );
		}
		// CWB
		if ( $fqsCqp || $cqpHere ) {
			$routes[] = array( 'what' => 'search, CWB',
				'via' => $fqsCqp ? "$fqsAt, engine cqp" : 'the flexicorp program with cqp here, on ' . $cqpReg,
				'ok' => $fqsCqp || $cqpHere );
			$routes[] = array( 'what' => 'frequencies, CWB',
				'via' => 'the flexicorp program with cqp here, on ' . $cqpReg . ( $cqpHere ? '' : ' (missing)' ),
				'ok' => $cqpHere );
		}
		if ( in_array( 'manatee', $engines, true ) )
			$routes[] = array( 'what' => 'search, Manatee', 'via' => "$fqsAt, engine manatee", 'ok' => true );
		$out['routes'] = $routes;
		// a query: pando's path and time for its first page (no total), run by the search's program
		if ( trim( (string) $query ) !== '' && $pp['problem'] === '' && $out['index']['ok'] ) {
			$t0 = microtime( true );
			$o = (string) shell_exec( escapeshellarg( $pp['path'] ) . ' --timing --limit 20 ' . escapeshellarg( $index ) . ' '
				. escapeshellarg( (string) $query ) . ' 2>&1' );
			$q = array( 'query' => (string) $query, 'wall_ms' => round( ( microtime( true ) - $t0 ) * 1000 ) );
			if ( preg_match( '/path=(\S+)/', $o, $m ) ) $q['path'] = $m[1];
			if ( preg_match( '/query_sec=([0-9.]+)/', $o, $m ) ) $q['query_ms'] = round( (float) $m[1] * 1000, 1 );
			if ( preg_match( '/^(?:Query error|Error): .*$/m', $o, $m ) ) $q['error'] = $m[0];
			$out['query'] = $q;
		}
		return $out;
	}
}

if ( ! function_exists( 'tt_fc_stack_check_page' ) ) {
	/** The report as a TEITOK page (admins only). */
	function tt_fc_stack_check_page( $root, $query = '' ) {
		$h = function ( $s ) { return htmlspecialchars( (string) $s, ENT_QUOTES, 'UTF-8' ); };
		if ( ! tt_fc_env_is_admin() ) return '<p>The stack check is for admins.</p>';
		$r = tt_fc_stack_check( $root, $query );
		// ✓ works, ✗ broken, – not used for this corpus (null)
		$mark = function ( $ok ) {
			if ( $ok === null ) return '<span style="color:#777">–</span>';
			return $ok ? '<span style="color:#2a7a2a">✓</span>' : '<span style="color:#b03030">✗</span>';
		};
		$o = '<h1>Stack check</h1><p>What this project\'s queries run on. Paths come from the settings named; '
			. 'nothing is searched for when a query runs.</p>';
		$o .= '<h2>Programs</h2><table class="rollovertable"><tr><th></th><th>program</th><th>path</th><th>from</th>'
			. '<th>build</th><th>file date</th></tr>';
		foreach ( $r['programs'] as $p ) {
			$o .= '<tr><td>' . $mark( $p['problem'] === '' ) . '</td><td>' . $h( $p['name'] ) . '</td><td><code>' . $h( $p['path'] )
				. '</code></td><td>' . $h( $p['source'] ) . '</td><td>' . $h( $p['problem'] !== '' ? $p['problem'] : $p['version'] )
				. ( ! empty( $p['note'] ) ? '<br><i>' . $h( $p['note'] ) . '</i>' : '' ) . '</td><td>' . $h( $p['built'] ?? '' ) . '</td></tr>';
		}
		$o .= '</table>';
		if ( ! $r['same_pando'] ) $o .= '<p>' . $mark( false ) . ' The programs are built from different pando commits.</p>';
		$o .= '<h2>Index</h2><p>' . $mark( $r['index']['state'] ) . ' pando: <code>' . $h( $r['index']['path'] ) . '</code>'
			. ( $r['index']['ok'] ? ( $r['index']['xidx'] ? ', with xidx (XML fragments)' : ', no xidx: hits without XML fragments' )
				: ( $r['index']['needed'] ? ': none' : ': none here, not needed (FQS searches its own copy)' ) ) . '</p>';
		$o .= '<p>' . $mark( $r['cqp']['here'] ? true : null ) . ' CWB: <code>' . $h( $r['cqp']['registry'] ) . '</code>'
			. ( $r['cqp']['here'] ? '' : ': none' ) . '</p>';
		if ( ! $r['index']['xidx_matches'] )
			$o .= '<p>' . $mark( false ) . ' The xidx is from another indexing run than the index (xidx build '
				. $h( $r['index']['xidx_build'] !== '' ? $r['index']['xidx_build'] : 'not recorded' ) . ', index build '
				. $h( $r['index']['index_build'] !== '' ? $r['index']['index_build'] : 'not recorded' )
				. '), so hits are shown without their XML. Reindex the corpus to build both again.</p>';
		$o .= '<h2>Routes</h2><table class="rollovertable"><tr><th></th><th>request</th><th>runs on</th></tr>';
		foreach ( $r['routes'] as $x )
			$o .= '<tr><td>' . $mark( $x['ok'] ) . '</td><td>' . $h( $x['what'] ) . '</td><td>' . $h( $x['via'] ) . '</td></tr>';
		$f = $r['fqs'];
		$o .= '</table><p>FQS: ' . $h( $f['url'] ) . ' (from ' . $h( $f['from'] ) . '), corpus ' . $h( $f['corpus'] ) . ': '
			. ( ! $f['answers'] ? 'does not answer'
				: ( $f['engines'] ? 'serves it with ' . $h( implode( ', ', $f['engines'] ) ) . ' (the first is the default)'
					: ( $f['serves'] ? 'serves it' : 'does not serve it' ) ) ) . '.</p>';
		$o .= '<h2>A query</h2><form method="get"><input type="hidden" name="action" value="flexicorp">'
			. '<input type="hidden" name="act" value="stackcheck"><input name="check_query" size="80" value="' . $h( $query ) . '">'
			. ' <input type="submit" value="Check"></form>';
		if ( ! empty( $r['query'] ) ) {
			$q = $r['query'];
			$o .= '<p>' . ( isset( $q['error'] ) ? $mark( false ) . ' ' . $h( $q['error'] )
				: 'pando path <code>' . $h( $q['path'] ?? '?' ) . '</code>, first page ' . $h( $q['query_ms'] ?? '?' ) . ' ms in pando, '
					. $h( $q['wall_ms'] ) . ' ms with the process' ) . '</p>';
		}
		return $o;
	}
}
