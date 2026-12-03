<?php
/**
 * fc_facsexport.php — the server side of the facsimile cut-out export (fc_facsexport.js).
 *
 * Two ajax requests of the hit popup's facsimile cut-out:
 *
 *   ajax=1&facs_meta=1&cid=…&tok=…   what the caption says about the hit's place in the document:
 *                                     { ok, title, folio, line, licence } (the folio is the <pb n> before
 *                                     the token, the line its <l n> or the <lb n> before it)
 *   ajax=1&facs_crop=1&cid=…&facs=…&x=&y=&w=&h=
 *                                     a PNG of that region of an image on another site that does not
 *                                     share its images with pages of other sites (no CORS), so the
 *                                     browser cannot save it from a canvas. Only for a @facs that the
 *                                     document itself names, on a public address (no fetching of
 *                                     arbitrary or internal URLs); IIIF images are asked for the region.
 *
 *   tt_fc_facsexport_serve( $projectRoot )  answers one of them and returns true, or returns false
 */

if ( ! function_exists( 'tt_fc_facsexport_serve' ) ) {

	/** Answer a facs_meta or facs_crop request (and return true); false when the request is neither. */
	function tt_fc_facsexport_serve( $projectRoot ) {
		$isMeta = (string) ( $_REQUEST['facs_meta'] ?? '' ) === '1';
		$isCrop = (string) ( $_REQUEST['facs_crop'] ?? '' ) === '1';
		if ( ! $isMeta && ! $isCrop ) return false;
		$path = tt_fc_facsexport_doc_path( $projectRoot, (string) ( $_REQUEST['cid'] ?? '' ) );
		$doc = $path !== '' ? tt_fc_facsexport_doc( $projectRoot, $path ) : null;
		if ( $isMeta ) {
			if ( ! headers_sent() ) header( 'Content-Type: application/json; charset=UTF-8' );
			$out = $doc ? tt_fc_facsexport_meta( $doc, (string) ( $_REQUEST['tok'] ?? '' ) ) : array( 'ok' => false, 'error' => 'document not found' );
			print json_encode( $out, JSON_UNESCAPED_UNICODE | JSON_UNESCAPED_SLASHES );
			return true;
		}
		$err = '';
		$png = $doc ? tt_fc_facsexport_crop( $doc, (string) ( $_REQUEST['facs'] ?? '' ), $_REQUEST, $err ) : null;
		if ( $png === null ) {
			http_response_code( $doc ? 422 : 404 );
			if ( ! headers_sent() ) header( 'Content-Type: text/plain; charset=UTF-8' );
			print $doc ? $err : 'document not found';
			return true;
		}
		if ( ! headers_sent() ) {
			header( 'Content-Type: image/png' );
			header( 'Cache-Control: private, max-age=3600' );
		}
		print $png;
		return true;
	}

	/** The document's file under the corpus's xmlfiles/ (cid with or without "xmlfiles/"), or ''. */
	function tt_fc_facsexport_doc_path( $projectRoot, $cid ) {
		$cid = trim( str_replace( '\\', '/', $cid ) );
		if ( $cid === '' || strpos( $cid, "\0" ) !== false ) return '';
		$base = realpath( rtrim( (string) $projectRoot, '/' ) . '/xmlfiles' );
		if ( ! $base ) return '';
		$rel = preg_replace( '#^xmlfiles/#', '', ltrim( $cid, '/' ) );
		if ( ! preg_match( '/\.xml$/i', $rel ) ) $rel .= '.xml';
		$p = realpath( $base . '/' . $rel );
		if ( ! $p || strpos( $p, $base . '/' ) !== 0 || ! is_file( $p ) ) return '';
		return $p;
	}

	/**
	 * The document through TEITOK's TTXML, as TEITOK's own pages read it (with an xmlindexer-backed TTXML: from the
	 * index, without parsing the whole document), or null when it does not load. $path: from tt_fc_facsexport_doc_path.
	 */
	function tt_fc_facsexport_doc( $projectRoot, $path ) {
		global $ttroot;
		if ( ! class_exists( 'TTXML' ) ) {
			if ( empty( $ttroot ) || ! is_file( "$ttroot/common/Sources/ttxml.php" ) ) return null;
			require_once "$ttroot/common/Sources/ttxml.php";
		}
		$root = realpath( $projectRoot );
		if ( ! $root ) return null;
		if ( realpath( getcwd() ) !== $root ) chdir( $root );   // TTXML reads xmlfiles/ relative to the project
		$rel = substr( $path, strlen( realpath( "$root/xmlfiles" ) ) + 1 );
		ob_start();
		$tt = new TTXML( $rel, 0, 'readonly' );   // readonly: from the index also for a logged-in user
		ob_end_clean();
		if ( ! empty( $tt->xh ) ) return $tt;   // light mode: the full tree is never loaded here
		return is_object( $tt->xml ) ? $tt : null;
	}

	/** The first non-empty text of the header's nodes that XPath $q (relative to the teiHeader) selects, spaces collapsed. */
	function tt_fc_facsexport_hfirst( $tt, $q ) {
		if ( ! isset( $tt->header ) || ! is_object( $tt->header ) ) return '';
		foreach ( (array) $tt->header->xpath( $q ) as $n ) {
			$t = trim( preg_replace( '/\s+/u', ' ', (string) $n ) );
			if ( $t !== '' ) return $t;
		}
		return '';
	}

	/**
	 * Title, folio, line and licence for the caption:
	 *   title    the first non-empty <title> in the teiHeader
	 *   licence  in the teiHeader's availability: a licence's @target, else a licence's text, else an availability/p
	 *   folio, line   TTXML's tokplace(): the <pb n> before the token; its <l n>, or the <lb n> before it on that page
	 */
	function tt_fc_facsexport_meta( $tt, $tok ) {
		$out = array( 'ok' => true, 'title' => tt_fc_facsexport_hfirst( $tt, './/title' ), 'folio' => '', 'line' => '', 'licence' => '' );
		foreach ( array( './/availability/licence/@target', './/availability/licence', './/availability/p' ) as $q ) {
			$out['licence'] = tt_fc_facsexport_hfirst( $tt, $q );
			if ( $out['licence'] !== '' ) break;
		}
		$place = method_exists( $tt, 'tokplace' ) ? $tt->tokplace( (string) $tok ) : null;
		if ( $place ) {
			$out['folio'] = $place['folio'];
			$out['line'] = $place['line'];
		}
		return $out;
	}

	/** Does the document name this image (an element with this @facs)? $facs: without a single quote. */
	function tt_fc_facsexport_names( $tt, $facs ) {
		$q = "//*[@facs='$facs']";
		if ( method_exists( $tt, 'exists_any' ) ) return (bool) $tt->exists_any( $q );   // from the index when there is one
		return (bool) $tt->xpath( $q );
	}

	/**
	 * The region of an external @facs image as PNG bytes, or null with $err set.
	 * $q: x, y, w, h (image pixels).
	 */
	function tt_fc_facsexport_crop( $doc, $facs, $q, &$err ) {
		$facs = trim( $facs );
		if ( ! preg_match( '#^https?://#i', $facs ) || strpos( $facs, "'" ) !== false ) {
			$err = 'only http(s) images are cropped here';
			return null;
		}
		if ( ! tt_fc_facsexport_names( $doc, $facs ) ) {
			$err = 'the document does not name this image';
			return null;
		}
		$x = max( 0, (int) ( $q['x'] ?? 0 ) );
		$y = max( 0, (int) ( $q['y'] ?? 0 ) );
		$w = (int) ( $q['w'] ?? 0 );
		$h = (int) ( $q['h'] ?? 0 );
		if ( $w <= 0 || $h <= 0 || $w > 20000 || $h > 20000 ) {
			$err = 'bad region';
			return null;
		}
		if ( ! function_exists( 'imagecreatefromstring' ) ) {
			$err = 'PHP has no GD (php-gd)';
			return null;
		}
		// a IIIF image is asked for the region only (same host as the @facs)
		$iiif = tt_fc_facsexport_iiif_base( $facs );
		$url = $iiif !== '' ? "$iiif/$x,$y,$w,$h/max/0/default.jpg" : $facs;
		$bytes = tt_fc_facsexport_fetch( $url, $err );
		if ( $bytes === null ) return null;
		@ini_set( 'memory_limit', '1024M' );
		$im = @imagecreatefromstring( $bytes );
		if ( ! $im ) {
			$err = 'the image could not be read';
			return null;
		}
		if ( $iiif === '' ) {
			$iw = imagesx( $im );
			$ih = imagesy( $im );
			$w = min( $w, $iw - $x );
			$h = min( $h, $ih - $y );
			if ( $w <= 0 || $h <= 0 ) {
				$err = 'region outside the image';
				return null;
			}
			$cut = imagecreatetruecolor( $w, $h );
			imagecopy( $cut, $im, 0, 0, $x, $y, $w, $h );
			imagedestroy( $im );
			$im = $cut;
		}
		ob_start();
		imagepng( $im, null, 6 );
		imagedestroy( $im );
		return (string) ob_get_clean();
	}

	/** The base of a IIIF Image API URL ({base}/{region}/{size}/{rotation}/{quality}.{format}), or ''. */
	function tt_fc_facsexport_iiif_base( $url ) {
		if ( preg_match( '#^(https?://.+?)/(full|square|\d+,\d+,\d+,\d+|pct:[\d.,]+)/(max|full|\^?!?\d*,\d*|\^?!?pct:[\d.]+|\^?max)/!?\d+(?:\.\d+)?/(default|color|gray|grey|bitonal|native)\.(jpe?g|png|tiff?|gif|webp|jp2)$#i', $url, $m ) ) {
			return $m[1];
		}
		return '';
	}

	/**
	 * GET a public http(s) URL (at most 80 MB, no redirects, the address pinned to the checked IPs),
	 * or null with $err set. Hosts that resolve to private, loopback or reserved addresses are refused.
	 */
	function tt_fc_facsexport_fetch( $url, &$err ) {
		$p = parse_url( $url );
		$host = isset( $p['host'] ) ? trim( $p['host'], '[]' ) : '';
		$scheme = strtolower( (string) ( $p['scheme'] ?? '' ) );
		if ( $host === '' || ( $scheme !== 'http' && $scheme !== 'https' ) ) {
			$err = 'bad image address';
			return null;
		}
		$port = isset( $p['port'] ) ? (int) $p['port'] : ( $scheme === 'https' ? 443 : 80 );
		$ips = filter_var( $host, FILTER_VALIDATE_IP ) ? array( $host ) : (array) @gethostbynamel( $host );
		if ( ! $ips ) {
			$err = "the image host $host does not resolve";
			return null;
		}
		foreach ( $ips as $ip ) {
			if ( ! filter_var( $ip, FILTER_VALIDATE_IP, FILTER_FLAG_NO_PRIV_RANGE | FILTER_FLAG_NO_RES_RANGE ) ) {
				$err = "the image host $host is not a public address";
				return null;
			}
		}
		if ( ! function_exists( 'curl_init' ) ) {
			$err = 'PHP has no curl (php-curl)';
			return null;
		}
		$max = 80 * 1024 * 1024;
		$buf = '';
		$ch = curl_init( $url );
		curl_setopt_array( $ch, array(
			CURLOPT_RESOLVE => array( "$host:$port:" . $ips[0] ),
			CURLOPT_FOLLOWLOCATION => false,
			CURLOPT_CONNECTTIMEOUT => 10,
			CURLOPT_TIMEOUT => 60,
			CURLOPT_USERAGENT => 'flexicorp facsimile export',
			CURLOPT_WRITEFUNCTION => function ( $c, $chunk ) use ( &$buf, $max ) {
				$buf .= $chunk;
				return strlen( $buf ) > $max ? 0 : strlen( $chunk );
			},
		) );
		if ( defined( 'CURLOPT_PROTOCOLS' ) ) curl_setopt( $ch, CURLOPT_PROTOCOLS, CURLPROTO_HTTP | CURLPROTO_HTTPS );
		$ok = curl_exec( $ch );
		$code = (int) curl_getinfo( $ch, CURLINFO_HTTP_CODE );
		$cerr = curl_error( $ch );
		curl_close( $ch );
		if ( ! $ok || $code !== 200 ) {
			$err = strlen( $buf ) > $max ? 'the image is larger than 80 MB' : "the image host answered " . ( $code ?: $cerr );
			return null;
		}
		return $buf;
	}
}
