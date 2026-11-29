<?php
	/**
	 * flexicorp extensions (dev/EXTENSIONS-PLAN.md): scripts, styles and view templates a project (or the
	 * shared project) declares in its settings, loaded after flexicorp's own parts:
	 *
	 *   <flexicorp>
	 *     <extensions>
	 *       <item key="compact" src="Scripts/compact_view.js" css="Scripts/compact_view.css" template="Pages/compact_view.html"/>
	 *     </extensions>
	 *   </flexicorp>
	 *
	 * src / css: a URL; a relative one is relative to the project's page (so "Scripts/x.js" is the project's
	 * Scripts folder). template: a file in the project or the shared project (relative to the project), whose
	 * markup is shown while the extension's view is chosen. Extensions are not part of flexicorp; ?noext=1
	 * leaves them all out. The browser side is fc_extensions.js.
	 */

	/** The declared extensions: [{id, src, css, template}], none with ?noext=1. */
	function tt_fc_extensions() {
		if ( ( $_GET['noext'] ?? '' ) === '1' ) return array();
		$items = function_exists( 'getset' ) ? getset( 'flexicorp/extensions', array() ) : array();
		$out = array();
		foreach ( is_array( $items ) ? $items : array() as $key => $item ) {
			if ( !is_array( $item ) ) continue;
			$id = strtolower( trim( (string) ( $item['key'] ?? $key ) ) );
			$src = trim( (string) ( $item['src'] ?? '' ) );
			if ( !preg_match( '/^[a-z][a-z0-9_-]{0,39}$/', $id ) || $src === '' ) continue;
			$out[] = array(
				'id' => $id,
				'src' => $src,
				'css' => trim( (string) ( $item['css'] ?? '' ) ),
				'template' => trim( (string) ( $item['template'] ?? '' ) ),
			);
		}
		return $out;
	}

	/** A cache-busting version for an asset that is a file in the project (its time), else ''. */
	function tt_fc_extension_version( $url, $projectRoot ) {
		if ( preg_match( '#^([a-z]+:)?//#i', $url ) || $url[0] === '/' ) return '';
		$file = rtrim( (string) $projectRoot, '/' ) . '/' . $url;
		return is_file( $file ) ? '?v=' . filemtime( $file ) : '';
	}

	/** <script>/<link> tags for the declared extensions (scripts deferred: they run after flexicorp's parts). */
	function tt_fc_extension_tags( array $extensions, $projectRoot ) {
		$tags = '';
		foreach ( $extensions as $ext ) {
			if ( $ext['css'] !== '' ) {
				$tags .= '<link rel="stylesheet" data-fc-extension="' . htmlspecialchars( $ext['id'] ) . '" href="'
					. htmlspecialchars( $ext['css'] . tt_fc_extension_version( $ext['css'], $projectRoot ) ) . '" />';
			}
			$tags .= '<script defer data-fc-extension="' . htmlspecialchars( $ext['id'] ) . '" src="'
				. htmlspecialchars( $ext['src'] . tt_fc_extension_version( $ext['src'], $projectRoot ) ) . '"></script>';
		}
		return $tags;
	}

	/**
	 * The extensions' view templates, each shown while its view is chosen. A template must be a file inside
	 * the project or the shared project (no other files are read).
	 */
	function tt_fc_extension_views( array $extensions, $projectRoot, $sharedFolder ) {
		$roots = array_filter( array( rtrim( (string) $projectRoot, '/' ), rtrim( (string) $sharedFolder, '/' ) ) );
		$html = '';
		foreach ( $extensions as $ext ) {
			if ( $ext['template'] === '' ) continue;
			// the path as written (an admin may link a file into the project): relative to the project, or an
			// absolute path under the project or the shared project; never with ".." in it
			$t = $ext['template'];
			$path = $t[0] === '/' ? $t : rtrim( (string) $projectRoot, '/' ) . '/' . $t;
			$inside = !preg_match( '#(^|/)\.\.(/|$)#', $t );
			if ( $inside ) {
				$inside = false;
				foreach ( $roots as $root ) {
					if ( $root !== '' && strpos( $path, $root . '/' ) === 0 ) $inside = true;
				}
			}
			$real = $path;
			if ( !$inside || !is_file( $real ) ) {
				$html .= '<p class="flexicorp-panel-note" x-show="isAdmin">Extension ' . htmlspecialchars( $ext['id'] )
					. ': its template ' . htmlspecialchars( $t ) . ' is not a file in this project or the shared project.</p>';
				continue;
			}
			// x-if: the markup exists (and its expressions run) only while the view is chosen
			$html .= '<template x-if="searchExtensionViewOf() === \'' . htmlspecialchars( $ext['id'] ) . '\'">'
				. '<div class="fc-extension-view" data-fc-extension="' . htmlspecialchars( $ext['id'] ) . '">'
				. file_get_contents( $real ) . '</div></template>';
		}
		return $html;
	}
?>
