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
 *     hitActions: [{ key: 'cite', label: 'Cite', title: '...',  // a link or button after each hit's Context link
 *       show(hit, ctx) { return true; },                         // optional: true where the action applies
 *       href(hit, ctx) { return 'https://...'; },                // a link (opens in a new tab) …
 *       run(hit, ctx) { ... } }],                                 // … or a function run on click
 *     tokenMarks: [{ key: 'name',                              // marks tokens in the hits' contexts: data-x-name on the token
 *       mark(token, hit, ctx) { return token.atts.upos === 'PROPN'; } }],   // true, or a string (the attribute's value)
 *     charts: [{ key: 'bubbles', label: 'Bubbles', title: '...', // a view of Stats → Frequency, after flexicorp's own
 *       available(data, ctx) { return true; },                   // optional: true where the chart fits the rows
 *       render(box, data, ctx) { ... return 'a note'; } }],      // draws into box (an empty element); data: frequencyChartData()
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

	// flexicorp's methods for the actions and charts (coreMethods): an extension cannot replace them
	const OWN = ['getHitActions', 'hitActionHref', 'runHitAction', 'frequencyChartData', 'frequencyExtensionCharts', 'frequencyExtensionChartOf', 'renderFrequencyExtensionChart', 'frequencyExtensionNote', 'applyExtensionTokenMarks'];

	// An address an action may link to: http(s), or relative to the page (no javascript: or data: addresses)
	function safeHref(v) {
		const u = String(v == null ? '' : v).trim();
		if (!u) return '';
		const scheme = /^([a-z][a-z0-9+.-]*):/i.exec(u);
		return !scheme || /^https?$/i.test(scheme[1]) ? u : '';
	}

	// The per-hit actions of the extensions, in registration order. ctx: { view, app } (app: the page's state, with the public helpers)
	function hitActions(def, st) {
		const out = [];
		for (const a of Array.isArray(def.hitActions) ? def.hitActions : []) {
			const key = String((a && a.key) || '').trim().toLowerCase();
			if (!idPattern.test(key) || !a.label || (typeof a.href !== 'function' && typeof a.run !== 'function')) {
				st.invalid.push('hit action ' + (key || '?'));
				console.error(`[flexicorp extension ${def.id}] hit action "${key}" needs a key, a label and href() or run(); not added`);
				continue;
			}
			out.push({
				id: `${def.id}-${key}`, extension: def.id, key, label: String(a.label), title: String(a.title || ''),
				show: typeof a.show === 'function' ? guard(def.id, `hit action ${key}: show`, a.show) : null,
				href: typeof a.href === 'function' ? guard(def.id, `hit action ${key}: href`, a.href) : null,
				run: typeof a.run === 'function' ? guard(def.id, `hit action ${key}: run`, a.run) : null,
			});
		}
		return out;
	}

	// The frequency charts of the extensions (Stats → Frequency): value ext-ID-KEY, like the result views
	function charts(def, st) {
		const out = [];
		for (const c of Array.isArray(def.charts) ? def.charts : []) {
			const key = String((c && c.key) || '').trim().toLowerCase();
			if (!idPattern.test(key) || !c.label || typeof c.render !== 'function') {
				st.invalid.push('chart ' + (key || '?'));
				console.error(`[flexicorp extension ${def.id}] chart "${key}" needs a key, a label and render(); not added`);
				continue;
			}
			out.push({
				value: `ext-${def.id}-${key}`, extension: def.id, key, label: String(c.label), title: String(c.title || ''),
				available: typeof c.available === 'function' ? guard(def.id, `chart ${key}: available`, c.available) : null,
				render: guard(def.id, `chart ${key}: render`, c.render),
			});
		}
		return out;
	}

	// The token marks of the extensions: each sets data-x-KEY on the tokens it marks; a key is the extension's own (one mark per key on the page)
	function tokenMarks(def, st, taken) {
		const out = [];
		for (const m of Array.isArray(def.tokenMarks) ? def.tokenMarks : []) {
			const key = String((m && m.key) || '').trim().toLowerCase();
			if (!idPattern.test(key) || typeof m.mark !== 'function' || taken.has(key)) {
				st.invalid.push('token mark ' + (key || '?'));
				console.error(`[flexicorp extension ${def.id}] token mark "${key}" needs a key not used by another mark and mark(); not added`);
				continue;
			}
			taken.add(key);
			out.push({ key, attr: 'data-x-' + key, mark: guard(def.id, `token mark ${key}`, m.mark) });
		}
		return out;
	}

	// flexicorp's own methods for the actions and charts (used by the result views' and the Stats panel's markup)
	function coreMethods(actions, chartList, marks) {
		const availCache = new WeakMap();
		return {
			/**
			 * Marks the tokens of a hit's context (the container flexicorp renders it in) with the extensions' token marks:
			 * mark(token, hit, ctx), token {id, text, atts, match}; true sets data-x-KEY="1", a non-empty string sets it to that string.
			 */
			applyExtensionTokenMarks(container, hit) {
				if (!marks.length || !container) return;
				const ids = new Set(this.getHitMatchIds(hit) || []);
				const ctx = { view: this.normalizeSearchViewMode(this.search && this.search.viewMode), app: this };
				container.querySelectorAll('tok, dtok, mtok').forEach((node) => {
					const token = this.hitTokenInfo(node);
					token.match = ids.has(token.id);
					for (const m of marks) {
						const r = m.mark.call(this, token, hit, ctx);
						if (r === true) node.setAttribute(m.attr, '1');
						else if (typeof r === 'string' && r !== '') node.setAttribute(m.attr, r);
					}
				});
			},

			/** The extensions' actions that apply to this hit (show() true, or no show()). */
			getHitActions(hit) {
				if (!actions.length || !hit) return [];
				const ctx = { view: this.normalizeSearchViewMode(this.search && this.search.viewMode), app: this };
				return actions.filter((a) => !a.show || a.show.call(this, hit, ctx) === true);
			},
			/** The action's link for this hit ('' for an action that runs a function). */
			hitActionHref(act, hit) {
				if (!act || !act.href) return '';
				return safeHref(act.href.call(this, hit, { view: this.normalizeSearchViewMode(this.search && this.search.viewMode), app: this }));
			},
			/** A click on an action: a link opens by itself; otherwise its run(). */
			runHitAction(act, hit, ev) {
				if (!act || this.hitActionHref(act, hit)) return;
				if (ev) ev.preventDefault();
				if (act.run) act.run.call(this, hit, { view: this.normalizeSearchViewMode(this.search && this.search.viewMode), app: this });
			},

			/**
			 * Public (extensions): the frequency rows as the Stats panel has them (its filter applied), in a plain shape:
			 * { query, fields (as shown), rawFields (as the engine names them), compare (the compared queries, [] without),
			 *   total, rows: [{ values (one per field), count, ipm, pct (null when unknown), queries ({query: count}, compared queries) }] }
			 */
			frequencyChartData() {
				const compare = typeof this.frequencyCompareQueries === 'function' ? this.frequencyCompareQueries() : [];
				const rows = (typeof this.frequencyChartRowsBase === 'function' ? this.frequencyChartRowsBase() : []).map((r) => {
					const queries = {};
					for (const q of compare) queries[q] = this.frequencyRowQueryCount(r, q);
					return { values: this.frequencyRowValuesArray(r), count: this.frequencyRowCount(r), ipm: this.frequencyRowIpmNumber(r), pct: this.frequencyRowPctNumber(r), queries };
				});
				return {
					query: typeof this.statsBaseQueryText === 'function' ? String(this.statsBaseQueryText() || '') : '',
					fields: this.frequencyFieldsArray(), rawFields: this.frequencyRawFields(), compare,
					total: rows.reduce((n, r) => n + r.count, 0), rows,
				};
			},
			/** The extensions' charts that fit the current rows (available() true, or no available()). */
			frequencyExtensionCharts() {
				if (!chartList.length) return [];
				const f = this.frequency;
				if (!f || !f.ran || !Array.isArray(f.rows) || !f.rows.length) return chartList.filter((c) => !c.available);
				// the buttons are drawn again on every change of the page: the rows' data is made once per set of rows (and table filter)
				const q = String(this.frequencyTableSearch || '');
				let hit = availCache.get(f.rows);
				if (!hit || hit.q !== q) { hit = { q, data: this.frequencyChartData() }; availCache.set(f.rows, hit); }
				return chartList.filter((c) => !c.available || c.available.call(this, hit.data, { app: this }) === true);
			},
			/** The chart of a view value (ext-ID-KEY), or null. */
			frequencyExtensionChartOf(mode) {
				return chartList.find((c) => c.value === mode) || null;
			},
			/** Draws the chosen extension chart into box (emptied first); its note (a string it returns) goes under it. */
			renderFrequencyExtensionChart(box) {
				const c = this.frequencyExtensionChartOf(this.frequencyVizMode);
				if (!c || !box) return;
				box.innerHTML = '';
				const note = c.render.call(this, box, this.frequencyChartData(), { app: this });
				this.frequencyExtensionNote = typeof note === 'string' ? note : '';
			},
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
		 * clashing names refused), their views for the Display select, their per-hit actions, a status per
		 * extension, their frequency charts, and flexicorp's own methods for both (`core`: getHitActions, hitActionHref,
		 * runHitAction, frequencyChartData, frequencyExtensionCharts, frequencyExtensionChartOf, renderFrequencyExtensionChart,
		 * applyExtensionTokenMarks).
		 */
		build(core) {
			const methods = {};
			const views = [];
			const actions = [];
			const chartList = [];
			const marks = [];
			const markKeys = new Set();
			const status = [];
			for (const def of registered) {
				const st = { id: def.id, label: String(def.label || def.id), ok: true, refused: [], invalid: [], error: '' };
				try {
					const bag = typeof def.methods === 'function' ? def.methods() : (def.methods || {});
					for (const [name, fn] of Object.entries(bag || {})) {
						if (name in core || name in methods || OWN.includes(name)) {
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
					actions.push(...hitActions(def, st));
					chartList.push(...charts(def, st));
					marks.push(...tokenMarks(def, st, markKeys));
				} catch (err) {
					st.ok = false;
					st.error = String((err && err.message) || err);
					console.error(`[flexicorp extension ${def.id}] could not be loaded:`, err);
				}
				status.push(st);
			}
			return { methods, views, actions, charts: chartList, marks, status, core: coreMethods(actions, chartList, marks) };
		},
	};
})();
