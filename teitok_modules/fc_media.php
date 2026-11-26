<?php
/**
 * fc_media.php — the sound (or video) file of a document, for the hit's sound button
 * (index.php?action=flexicorp&act=media&cid=xmlfiles/…xml). Reads only the start of the XML file, up to
 * the end of its teiHeader, never the whole document, and answers {"ok", "url", "kind"} or {"ok": false}.
 *
 * The URL as TEITOK's own document views find it (ttxml.php): the first <media> inside <recording> in the
 * header (else any <media> there), audio before video; a URL with http as it is, a path that exists in the
 * project as it is, else under Audio/ when the file is there, else under defaults/media/baseurl (or
 * defaults/base/media, default Audio). The answer is relative to the project's index.php.
 *
 * It runs inside the project's index.php, so the project's own access check has run; it names one file
 * and gives none of the document's text.
 */

require_once __DIR__ . '/fc_teitok_env.php';

if ( ! function_exists( 'tt_fc_media_header' ) ) {
	/** The XML file's text up to and including </teiHeader> (at most $max bytes), or '' when unreadable. */
	function tt_fc_media_header( $path, $max = 4194304 ) {
		$fh = @fopen( $path, 'rb' );
		if ( ! $fh ) return '';
		$buf = '';
		while ( ! feof( $fh ) && strlen( $buf ) < $max ) {
			$buf .= (string) fread( $fh, 65536 );
			$end = stripos( $buf, '</teiHeader>' );
			if ( $end !== false ) { $buf = substr( $buf, 0, $end + 12 ); break; }
			// a document without a teiHeader: the header part is over once the text starts
			if ( preg_match( '/<(text|body)[\s>]/i', $buf, $m, PREG_OFFSET_CAPTURE ) ) { $buf = substr( $buf, 0, $m[0][1] ); break; }
		}
		fclose( $fh );
		return $buf;
	}
}

if ( ! function_exists( 'tt_fc_media_find' ) ) {
	/** array( HTTP status, payload ) for document $cid of the project at $root. */
	function tt_fc_media_find( $root, $cid ) {
		$root = rtrim( (string) $root, '/' );
		$cid = ltrim( str_replace( '\\', '/', trim( (string) $cid ) ), '/' );
		if ( $cid === '' ) return array( 400, array( 'ok' => false, 'error' => 'cid is required' ) );
		if ( strpos( $cid, '/' ) === false ) $cid = "xmlfiles/$cid";
		if ( ! preg_match( '/\.xml$/i', $cid ) ) $cid .= '.xml';
		$real = realpath( "$root/$cid" );
		$xmlRoot = realpath( "$root/xmlfiles" );
		if ( $real === false || $xmlRoot === false || strpos( $real, $xmlRoot . '/' ) !== 0 )
			return array( 404, array( 'ok' => false, 'error' => 'no such document' ) );
		$head = tt_fc_media_header( $real );
		$scope = preg_match( '/<recording\b.*?<\/recording>/is', $head, $m ) ? $m[0] : $head;
		$found = array();
		if ( preg_match_all( '/<media\b[^>]*>/i', $scope, $all ) ) {
			foreach ( $all[0] as $tag ) {
				$attr = function ( $n ) use ( $tag ) {
					return preg_match( '/\s' . $n . '\s*=\s*(["\'])(.*?)\1/i', $tag, $a ) ? html_entity_decode( $a[2], ENT_QUOTES | ENT_XML1, 'UTF-8' ) : '';
				};
				$url = trim( $attr( 'url' ) );
				if ( $url === '' || $attr( 'missing' ) !== '' ) continue;
				$mime = strtolower( $attr( 'mimeType' ) !== '' ? $attr( 'mimeType' ) : $attr( 'mimetype' ) );
				$kind = strpos( $mime, 'video' ) === 0 || preg_match( '/\.(mp4|webm|mov|avi)$/i', $url ) ? 'video' : 'audio';
				$found[] = array( 'url' => $url, 'kind' => $kind );
			}
		}
		usort( $found, function ( $a, $b ) { return ( $a['kind'] === 'audio' ? 0 : 1 ) - ( $b['kind'] === 'audio' ? 0 : 1 ); } );
		foreach ( $found as $f ) {
			$u = $f['url'];
			if ( ! preg_match( '#^https?://#i', $u ) ) {
				$u = ltrim( $u, '/' );
				if ( is_file( "$root/$u" ) ) { /* a path in the project, as it is */ }
				elseif ( is_file( "$root/Audio/$u" ) ) $u = "Audio/$u";
				else {
					$base = function_exists( 'getset' ) ? trim( (string) getset( 'defaults/media/baseurl', '' ) ) : '';
					if ( $base === '' && function_exists( 'getset' ) ) $base = trim( (string) getset( 'defaults/base/media', '' ) );
					if ( $base === '' ) continue;   // a local file that is not there: TEITOK skips it too
					$u = rtrim( $base, '/' ) . '/' . $u;
				}
			}
			return array( 200, array( 'ok' => true, 'url' => $u, 'kind' => $f['kind'] ) );
		}
		return array( 404, array( 'ok' => false, 'error' => 'no sound file for this document' ) );
	}
}

if ( ! function_exists( 'tt_fc_media_send' ) ) {
	/** Answer the request with the document's media URL as JSON, and end it. */
	function tt_fc_media_send( $root ) {
		list( $status, $payload ) = tt_fc_media_find( $root, (string) ( $_REQUEST['cid'] ?? '' ) );
		while ( ob_get_level() > 0 ) ob_end_clean();
		if ( ! headers_sent() ) {
			http_response_code( $status );
			header( 'Content-Type: application/json; charset=UTF-8' );
			header( 'Cache-Control: private, max-age=300' );
		}
		print json_encode( $payload, JSON_UNESCAPED_UNICODE | JSON_UNESCAPED_SLASHES );
		exit;
	}
}
