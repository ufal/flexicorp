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
		$dom = $path !== '' ? tt_fc_facsexport_load( $path ) : null;
		if ( $isMeta ) {
			if ( ! headers_sent() ) header( 'Content-Type: application/json; charset=UTF-8' );
			$out = $dom ? tt_fc_facsexport_meta( $dom, (string) ( $_REQUEST['tok'] ?? '' ) ) : array( 'ok' => false, 'error' => 'document not found' );
			print json_encode( $out, JSON_UNESCAPED_UNICODE | JSON_UNESCAPED_SLASHES );
			return true;
		}
		$err = '';
		$png = $dom ? tt_fc_facsexport_crop( $dom, (string) ( $_REQUEST['facs'] ?? '' ), $_REQUEST, $err ) : null;
		if ( $png === null ) {
			http_response_code( $dom ? 422 : 404 );
			if ( ! headers_sent() ) header( 'Content-Type: text/plain; charset=UTF-8' );
			print $dom ? $err : 'document not found';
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

	/** The document as a DOM (no network, no entity expansion), or null. */
	function tt_fc_facsexport_load( $path ) {
		if ( ! class_exists( 'DOMDocument' ) ) return null;
		$dom = new DOMDocument();
		$prev = libxml_use_internal_errors( true );
		$ok = $dom->load( $path, LIBXML_NONET | LIBXML_PARSEHUGE | LIBXML_COMPACT );
		libxml_clear_errors();
		libxml_use_internal_errors( $prev );
		return $ok ? $dom : null;
	}

	/** The first non-empty text of an XPath query (attribute value or element text, spaces collapsed). */
	function tt_fc_facsexport_first( DOMXPath $xp, $query, $context = null ) {
		$nodes = $context ? @$xp->query( $query, $context ) : @$xp->query( $query );
		if ( ! $nodes ) return '';
		foreach ( $nodes as $n ) {
			$t = trim( preg_replace( '/\s+/u', ' ', (string) $n->textContent ) );
			if ( $t !== '' ) return $t;
		}
		return '';
	}

	/** Title, folio, line and licence for the caption. */
	function tt_fc_facsexport_meta( DOMDocument $dom, $tok ) {
		$xp = new DOMXPath( $dom );
		$out = array(
			'ok' => true,
			'title' => tt_fc_facsexport_first( $xp, '//teiHeader/fileDesc/titleStmt/title | //teiHeader//title' ),
			'folio' => '',
			'line' => '',
			// a licence's link (target) when it has one, else its text, else the availability statement
			'licence' => tt_fc_facsexport_first( $xp, '//teiHeader//availability/licence/@target | //teiHeader//availability/licence | //teiHeader//availability/p' ),
		);
		$tok = trim( $tok );
		if ( $tok !== '' && preg_match( '/^[A-Za-z0-9_.:\-]+$/', $tok ) ) {
			$node = $xp->query( "//*[@id='$tok' or @xml:id='$tok']" );
			$el = ( $node && $node->length ) ? $node->item( 0 ) : null;
			if ( $el ) {
				$out['folio'] = tt_fc_facsexport_first( $xp, '(preceding::pb[@n])[last()]/@n', $el );
				$out['line'] = tt_fc_facsexport_first( $xp, 'ancestor::l[@n][1]/@n', $el );
				if ( $out['line'] === '' ) {
					// the line break before the token, when no page break comes between them
					$lb = $xp->query( '(preceding::lb[@n])[last()]', $el );
					$lbEl = ( $lb && $lb->length ) ? $lb->item( 0 ) : null;
					if ( $lbEl && (int) $xp->evaluate( 'count(preceding::pb)', $lbEl ) === (int) $xp->evaluate( 'count(preceding::pb)', $el ) ) {
						$out['line'] = trim( $lbEl->getAttribute( 'n' ) );
					}
				}
			}
		}
		return $out;
	}

	/**
	 * The region of an external @facs image as PNG bytes, or null with $err set.
	 * $q: x, y, w, h (image pixels).
	 */
	function tt_fc_facsexport_crop( DOMDocument $dom, $facs, $q, &$err ) {
		$facs = trim( $facs );
		if ( ! preg_match( '#^https?://#i', $facs ) || strpos( $facs, "'" ) !== false ) {
			$err = 'only http(s) images are cropped here';
			return null;
		}
		$xp = new DOMXPath( $dom );
		$named = $xp->query( "//*[@facs='$facs']" );
		if ( ! $named || ! $named->length ) {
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
