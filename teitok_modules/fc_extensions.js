/**
 * flexicorp extensions (dev/EXTENSIONS-PLAN.md): project-declared scripts that add result views and
 * functions without changing flexicorp's own files. They are not part of flexicorp and may break after an
 * update; admins see which ones are active, and ?noext=1 turns them all off.
 *
 * An extension script (declared in the settings: <flexicorp><extensions><item key="ID" src="..."/>) calls
 *
 *   window.ttFlexicorpExtensions.register({
 *     id: 'compact',                       // the key of its settings item
 *     label: 'Compact sentences',
 *     views: [{ key: 'compact', label: 'Compact sentences' }],   // offered in the Display select
 *     methods() { return { myHelper() { ... } }; },             // or a plain object
 *   });
 *
 * The methods are added to the page's state after flexicorp's own; a name flexicorp (or an earlier
 * extension) already uses is refused, so an extension adds and never replaces. Each method runs in an
 * error guard: an exception is logged and the method returns undefined, the page goes on.
 * A view's markup is the extension's template (settings: template="Pages/....html"), shown while
 * searchExtensionViewOf() is the extension's id; it reads the hits through flexicorp's public helpers
 * (getMergedSearchHits(), getRenderedXmlContext(hit), getGroupedAlignedCompanions(hit), openCorpusContext(hit)).
 */
(function () {
	'use strict';
	if (window.ttFlexicorpExtensions) return;
	const registered = [];
	const disabled = /[?&]noext=1(&|$)/.test(window.location.search);
	const idPattern = /^[a-z][a-z0-9_-]{0,39}$/;

	function guard(extId, name, fn) {
		return function guardedExtensionMethod(...args) {
			try {
				return fn.apply(this, args);
			} catch (err) {
				console.error(`[flexicorp extension ${extId}] ${name}:`, err);
				return undefined;
			}
		};
	}

	window.ttFlexicorpExtensions = {
		disabled,

		register(def) {
			if (disabled) return;
			const id = def && typeof def.id === 'string' ? def.id.trim().toLowerCase() : '';
			if (!idPattern.test(id)) {
				console.error('[flexicorp] extension not registered: id must be letters, digits, - or _ (got', def && def.id, ')');
				return;
			}
			if (registered.some((d) => d.id === id)) {
				console.error(`[flexicorp] extension "${id}" registered twice; the second one is ignored`);
				return;
			}
			registered.push(Object.assign({}, def, { id }));
		},

		/**
		 * Called by flexicorp.js once its own state is assembled (`core`): the extensions' methods (guarded,
		 * clashing names refused), their views for the Display select, and a status per extension.
		 */
		build(core) {
			const methods = {};
			const views = [];
			const status = [];
			for (const def of registered) {
				const st = { id: def.id, label: String(def.label || def.id), ok: true, refused: [], error: '' };
				try {
					const bag = typeof def.methods === 'function' ? def.methods() : (def.methods || {});
					for (const [name, fn] of Object.entries(bag || {})) {
						if (name in core || name in methods) {
							st.refused.push(name);
							console.error(`[flexicorp extension ${def.id}] "${name}" is already defined; not replaced`);
							continue;
						}
						methods[name] = typeof fn === 'function' ? guard(def.id, name, fn) : fn;
					}
					for (const v of Array.isArray(def.views) ? def.views : []) {
						const key = String((v && v.key) || '').trim().toLowerCase();
						if (!idPattern.test(key)) continue;
						views.push({ value: `ext-${def.id}-${key}`, label: String(v.label || key), extension: def.id, key });
					}
				} catch (err) {
					st.ok = false;
					st.error = String((err && err.message) || err);
					console.error(`[flexicorp extension ${def.id}] could not be loaded:`, err);
				}
				status.push(st);
			}
			return { methods, views, status };
		},
	};
})();
