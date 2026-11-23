/**
 * flexicorp TEITOK UI: the hit popup's facsimile cut-out, drawn and exported for an article.
 *
 * On screen: the crop of the page image (the line, or the line with the lines above and below), with the
 * hit's words emphasised: everything else dimmed (a veil with holes, the default), a box, or nothing.
 * Export: the same crop drawn at the image's own pixels on a canvas (or reduced for the screen), with
 * the emphasis, as a PNG; or as an SVG with the image and an editable caption (fc_chart_svg.js, as the
 * Stats charts). The caption says what the image shows: corpus, document, folio and line, the query,
 * the image's source and licence when known, a link back to the hit, the date.
 *
 * Images from other sites: a canvas can only be saved when the image's site allows it (CORS). Images on
 * this site are always fine; a IIIF image is asked for the region; otherwise the server crops it
 * (fc_facsexport.php). When none of that works the export buttons go away, with a note for admins.
 *
 * Methods of the flexicorpRoot Alpine component, mixed in by flexicorpApp() through
 * window.ttFlexicorpCoreParts; `this` is the component. fc_hitdetail.js opens the modal and calls
 *   facsExportMount(overlay)    once, when the modal is built
 *   facsExportShow({ cid, facs, imgUrl, img, bbox, rects, jumpTok, hit })   when its image has loaded
 */
window.ttFlexicorpCoreParts = window.ttFlexicorpCoreParts || {};
window.ttFlexicorpCoreParts.facsexport = function () {
	const PREVIEW_MAX_W = 720;
	const PREVIEW_MAX_H = 560;
	const SCREEN_MAX_W = 1400; // "screen" size: at most this wide (never enlarged)
	const VEIL = 'rgba(232, 232, 232, 0.74)';
	const BOX = 'rgba(214, 140, 0, 0.95)';
	const PREFS_KEY = 'flexicorp.facsExport';
	const IIIF_RE = /^(https?:\/\/.+?)\/(full|square|\d+,\d+,\d+,\d+|pct:[\d.,]+)\/(max|full|\^?!?\d*,\d*|\^?!?pct:[\d.]+|\^?max)\/!?\d+(?:\.\d+)?\/(default|color|gray|grey|bitonal|native)\.(jpe?g|png|tiff?|gif|webp|jp2)$/i;
	const OPTIONS = {
		emphasis: [['veil', 'Dim the rest'], ['box', 'Box'], ['none', 'None']],
		context: [['line', 'Line'], ['lines3', 'Line with the lines above and below']],
		size: [['print', 'Print (full resolution)'], ['screen', 'Screen']],
	};

	// state of the open cut-out (kept out of the Alpine component: it holds an image element)
	let S = null;
	const metaCache = new Map();
	const iiifInfoCache = new Map();

	const today = () => new Date().toISOString().slice(0, 10);
	const esc = (s) => String(s == null ? '' : s).replace(/[&<>"']/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]));
	const iiifBase = (url) => { const m = IIIF_RE.exec(String(url || '')); return m ? m[1] : ''; };
	const sameOrigin = (url) => { try { return new URL(url, window.location.href).origin === window.location.origin; } catch (_) { return false; } };
	const pageUrl = (params) => {
		const u = new URL(window.location.pathname, window.location.origin);
		for (const [k, v] of Object.entries(params)) u.searchParams.set(k, v);
		// spaces as %20, not + (jmp="w-2 w-8" in links that are read by TEITOK and kept in captions)
		return u.toString().replace(/\+/g, '%20');
	};

	function readPrefs() {
		const p = { emphasis: 'veil', context: 'line', size: 'print', open: false };
		try {
			const raw = JSON.parse(window.localStorage.getItem(PREFS_KEY) || '{}');
			for (const k of Object.keys(OPTIONS)) if (OPTIONS[k].some((o) => o[0] === raw[k])) p[k] = raw[k];
			p.open = raw.open === true;
		} catch (_) { /* no storage: defaults */ }
		return p;
	}
	function savePrefs(p) {
		try { window.localStorage.setItem(PREFS_KEY, JSON.stringify(p)); } catch (_) { /* no storage */ }
	}

	/** An image from a URL through fetch (as a blob, so a canvas with it can be saved), or a rejection. */
	async function fetchImage(url, init) {
		const res = await fetch(url, Object.assign({ cache: 'no-store' }, init || {}));
		if (!res.ok) {
			let why = `HTTP ${res.status}`;
			try { const t = (await res.text()).trim(); if (t && t.length < 300) why = t; } catch (_) { /* none */ }
			throw new Error(why);
		}
		const blob = await res.blob();
		const src = URL.createObjectURL(blob);
		try {
			const img = new Image();
			await new Promise((ok, fail) => { img.onload = ok; img.onerror = () => fail(new Error('not an image')); img.src = src; });
			return img;
		} finally {
			setTimeout(() => URL.revokeObjectURL(src), 0);
		}
	}

	/** A canvas holding (part of) an image; throws when it cannot be read back (a tainted canvas). */
	function canvasFrom(img, sx, sy, sw, sh) {
		const c = document.createElement('canvas');
		c.width = Math.max(1, Math.round(sw));
		c.height = Math.max(1, Math.round(sh));
		c.getContext('2d').drawImage(img, sx, sy, sw, sh, 0, 0, c.width, c.height);
		c.getContext('2d').getImageData(0, 0, 1, 1);
		return c;
	}

	/** The hit's word boxes, slightly enlarged, in region coordinates (k = output pixels per image pixel). */
	function holes(rects, R, k) {
		return rects.map(([x1, y1, x2, y2]) => {
			const pad = Math.max(1, Math.round((y2 - y1) * 0.1));
			return [(x1 - pad - R.x) * k, (y1 - pad - R.y) * k, (x2 - x1 + 2 * pad) * k, (y2 - y1 + 2 * pad) * k];
		});
	}

	/** The emphasis on a 2D canvas context of size W×H. */
	function drawEmphasis(ctx, mode, rects, R, k, W, H) {
		if (mode === 'none' || !rects.length) return;
		const hs = holes(rects, R, k);
		if (mode === 'veil') {
			ctx.save();
			ctx.beginPath();
			ctx.rect(0, 0, W, H);
			for (const [x, y, w, h] of hs) ctx.rect(x, y, w, h);
			ctx.fillStyle = VEIL;
			ctx.fill('evenodd');
			ctx.restore();
		} else if (mode === 'box') {
			ctx.save();
			ctx.strokeStyle = BOX;
			ctx.lineWidth = Math.max(2, Math.round((R.lineH || 20) * k * 0.07));
			for (const [x, y, w, h] of hs) ctx.strokeRect(x, y, w, h);
			ctx.restore();
		}
	}

	/** The same emphasis as SVG markup over a W×H region. */
	function emphasisSvg(mode, rects, R, k, W, H) {
		if (mode === 'none' || !rects.length) return '';
		const hs = holes(rects, R, k);
		if (mode === 'veil') {
			const d = `M0 0H${W}V${H}H0Z` + hs.map(([x, y, w, h]) => `M${x} ${y}h${w}v${h}h${-w}Z`).join('');
			return `<path d="${d}" fill="${VEIL}" fill-rule="evenodd"/>`;
		}
		const sw = Math.max(2, Math.round((R.lineH || 20) * k * 0.07));
		return hs.map(([x, y, w, h]) => `<rect x="${x}" y="${y}" width="${w}" height="${h}" fill="none" stroke="${BOX}" stroke-width="${sw}"/>`).join('');
	}

	return {
		/** A UI text, translated by TEITOK in the page (#flexicorp-facs-export-strings), else the English. */
		fxT(key, fallback) {
			const el = document.querySelector(`#flexicorp-facs-export-strings [data-k="${key}"]`);
			const t = el ? String(el.textContent || '').trim() : '';
			return t && !/^\{%/.test(t) ? t : fallback;
		},

		/** The controls under the crop (once per modal). */
		facsExportMount(overlay) {
			const body = overlay && overlay.querySelector('.flexicorp-facs-cutout-body');
			if (!body || body.querySelector('.flexicorp-facs-export')) return;
			const prefs = readPrefs();
			const select = (name, label) => `<label class="flexicorp-facs-export-opt">${esc(this.fxT(name, label))}
				<select data-fx="${name}">${OPTIONS[name].map(([v, l]) => `<option value="${v}"${prefs[name] === v ? ' selected' : ''}>${esc(this.fxT(`${name}.${v}`, l))}</option>`).join('')}</select></label>`;
			// under the image only the download and a button for the rest (as ocr-edit's tool panels)
			const box = document.createElement('div');
			box.className = 'flexicorp-facs-export';
			box.innerHTML = `
				<div class="flexicorp-facs-export-actions">
					<button type="button" class="btn btn-sm btn-outline-secondary" data-fx-act="png">${esc(this.fxT('png', 'Download PNG'))}</button>
					<button type="button" class="btn btn-sm btn-outline-secondary flexicorp-facs-export-toggle" data-fx-act="toggle" aria-expanded="false" title="${esc(this.fxT('options.title', 'Emphasis, context, size, caption, SVG'))}">${esc(this.fxT('options', 'Options'))} ▾</button>
					<span class="flexicorp-facs-export-status" role="status" aria-live="polite"></span>
				</div>
				<div class="flexicorp-facs-export-panel" hidden>
					<div class="flexicorp-facs-export-opts">${select('emphasis', 'Emphasis')}${select('context', 'Context')}${select('size', 'Size')}</div>
					<textarea class="flexicorp-facs-export-caption" rows="4" spellcheck="false" aria-label="${esc(this.fxT('caption', 'Caption'))}"></textarea>
					<div class="flexicorp-facs-export-actions">
						<button type="button" class="btn btn-sm btn-outline-secondary" data-fx-act="svg">${esc(this.fxT('svg', 'Download SVG with caption'))}</button>
						<button type="button" class="btn btn-sm btn-outline-secondary" data-fx-act="copy">${esc(this.fxT('copy', 'Copy caption'))}</button>
					</div>
				</div>
				<div class="flexicorp-facs-export-adminnote" hidden></div>`;
			// the download sits in the row with the link to the full view
			const meta = body.querySelector('.flexicorp-facs-cutout-meta');
			if (meta) meta.insertBefore(box, meta.firstChild);
			else body.appendChild(box);
			this._facsExportTogglePanel(prefs.open);
			box.addEventListener('change', (e) => {
				const name = e.target && e.target.getAttribute('data-fx');
				if (!name) return;
				const p = readPrefs();
				p[name] = e.target.value;
				savePrefs(p);
				this.facsExportDrawPreview();
			});
			box.querySelector('.flexicorp-facs-export-caption').addEventListener('input', () => { if (S) S.captionEdited = true; });
			box.addEventListener('click', (e) => {
				const act = e.target && e.target.closest && e.target.closest('[data-fx-act]');
				if (!act) return;
				const what = act.getAttribute('data-fx-act');
				if (what === 'toggle') this._facsExportTogglePanel();
				else if (what === 'png') this.facsExportPng();
				else if (what === 'svg') this.facsExportSvg();
				else if (what === 'copy') this.facsExportCopyCaption();
			});
		},

		/** Show or hide the options (emphasis, context, size, caption, SVG); remembered. */
		_facsExportTogglePanel(on) {
			const overlay = document.getElementById('flexicorp-facs-cutout-overlay');
			const panel = overlay && overlay.querySelector('.flexicorp-facs-export-panel');
			const btn = overlay && overlay.querySelector('.flexicorp-facs-export-toggle');
			if (!panel) return;
			const open = on === undefined ? panel.hidden : !!on;
			panel.hidden = !open;
			if (btn) {
				btn.setAttribute('aria-expanded', open ? 'true' : 'false');
				btn.classList.toggle('flexicorp-facs-export-toggle--on', open);
			}
			const p = readPrefs();
			if (p.open !== open) { p.open = open; savePrefs(p); }
		},

		/** A new hit in the modal: its image has loaded. */
		facsExportShow(info) {
			S = Object.assign({ captionEdited: false, meta: null, imageInfo: null, exportBroken: false }, info);
			S.lineH = S.bbox[3] - S.bbox[1];
			const overlay = document.getElementById('flexicorp-facs-cutout-overlay');
			const box = overlay && overlay.querySelector('.flexicorp-facs-export');
			if (box) {
				box.querySelectorAll('[data-fx-act="png"], [data-fx-act="svg"]').forEach((b) => { b.hidden = false; });
				const note = box.querySelector('.flexicorp-facs-export-adminnote');
				if (note) { note.hidden = true; note.textContent = ''; }
				this._facsExportStatus('');
			}
			this.facsExportDrawPreview();
			this._facsExportFillCaption();
			const cur = S;
			Promise.all([this._facsExportMeta(cur), this._facsExportImageInfo(cur)]).then(() => {
				if (S === cur) this._facsExportFillCaption();
			});
		},

		/** The region of the page image for the chosen context, in image pixels (whole numbers, inside the image). */
		facsExportRegion() {
			if (!S) return null;
			const ctx = readPrefs().context;
			let [x1, y1, x2, y2] = S.bbox;
			if (ctx === 'lines3') {
				y1 -= S.lineH;
				y2 += S.lineH;
			}
			const W = S.img ? S.img.naturalWidth : Infinity;
			const H = S.img ? S.img.naturalHeight : Infinity;
			x1 = Math.max(0, Math.floor(x1));
			y1 = Math.max(0, Math.floor(y1));
			x2 = Math.min(W, Math.ceil(x2));
			y2 = Math.min(H, Math.ceil(y2));
			return { x: x1, y: y1, w: Math.max(1, x2 - x1), h: Math.max(1, y2 - y1), lineH: S.lineH };
		},

		/** The crop on screen (CSS background of the page image) with the emphasis as SVG on top. */
		facsExportDrawPreview() {
			const overlay = document.getElementById('flexicorp-facs-cutout-overlay');
			const stage = overlay && overlay.querySelector('.flexicorp-facs-cutout-stage');
			if (!stage || !S) return;
			const R = this.facsExportRegion();
			const k = Math.max(0.05, Math.min(PREVIEW_MAX_W / R.w, PREVIEW_MAX_H / R.h));
			const W = R.w * k;
			const H = R.h * k;
			stage.textContent = '';
			Object.assign(stage.style, {
				position: 'relative', overflow: 'hidden', display: 'block', margin: '0 auto',
				backgroundImage: `url("${S.imgUrl.replace(/"/g, '%22')}")`, backgroundRepeat: 'no-repeat',
				backgroundSize: `${S.img.naturalWidth * k}px ${S.img.naturalHeight * k}px`,
				backgroundPosition: `${-R.x * k}px ${-R.y * k}px`, width: `${W}px`, height: `${H}px`,
			});
			const svg = emphasisSvg(readPrefs().emphasis, S.rects || [], R, k, W, H);
			if (svg) {
				stage.insertAdjacentHTML('beforeend',
					`<svg class="flexicorp-facs-cutout-emph" width="${W}" height="${H}" viewBox="0 0 ${W} ${H}" aria-hidden="true">${svg}</svg>`);
			}
		},

		/** Caption facts from the document (title, folio, line, licence), cached per document and word. */
		async _facsExportMeta(st) {
			const key = `${st.cid}\u0000${st.jumpTok}`;
			if (!metaCache.has(key)) {
				metaCache.set(key, fetch(pageUrl({ action: this.action || 'flexicorp', ajax: '1', facs_meta: '1', cid: st.cid, tok: st.jumpTok }), { credentials: 'same-origin' })
					.then((r) => (r.ok ? r.json() : null)).catch(() => null));
			}
			st.meta = await metaCache.get(key);
		},

		/** Licence and attribution of a IIIF image (its info.json), when it has them. */
		async _facsExportImageInfo(st) {
			const base = iiifBase(st.imgUrl);
			if (!base) return;
			if (!iiifInfoCache.has(base)) {
				iiifInfoCache.set(base, fetch(`${base}/info.json`).then((r) => (r.ok ? r.json() : null)).catch(() => null));
			}
			const j = await iiifInfoCache.get(base);
			if (!j) return;
			const text = (v) => {
				if (!v) return '';
				if (typeof v === 'string') return v;
				if (Array.isArray(v)) return v.map(text).filter(Boolean).join('; ');
				if (typeof v === 'object') {
					if (v['@value']) return String(v['@value']);
					if (v.value) return text(v.value);
					const langs = Object.values(v);
					return langs.length ? text(langs[0]) : '';
				}
				return String(v);
			};
			const strip = (s) => String(s || '').replace(/<[^>]*>/g, '').trim();
			st.imageInfo = {
				licence: strip(text(j.rights || j.license)),
				attribution: strip(text(j.attribution || (j.requiredStatement && j.requiredStatement.value))),
			};
		},

		/** The caption, as lines. */
		facsExportCaptionLines() {
			if (!S) return [];
			const m = S.meta || {};
			const corpus = String(document.title || '').trim();
			const cidShort = String(S.cid || '').replace(/^xmlfiles\//, '');
			const title = m.title ? `${m.title} (${cidShort})` : cidShort;
			const place = [];
			// <pb n>: a folio (12r), a page number, or a name of its own (avers)
			if (m.folio) {
				if (/^\d+[rv]$/i.test(m.folio)) place.push(`${this.fxT('cap.folio', 'fol.')} ${m.folio}`);
				else if (/^\d+$/.test(m.folio)) place.push(`${this.fxT('cap.page', 'p.')} ${m.folio}`);
				else place.push(m.folio);
			}
			if (m.line) place.push(`${this.fxT('cap.line', 'line')} ${m.line}`);
			let query = typeof this.statsBaseQueryText === 'function' ? this.statsBaseQueryText() : String((this.search && this.search.query) || '');
			// the query that found the hit, without counting or sorting clauses
			if (typeof this.stripAggregationClausesFromQuery === 'function') query = this.stripAggregationClausesFromQuery(query);
			const facsName = /^https?:/i.test(S.facs) ? S.facs : String(S.facs || '').replace(/^Facsimile\//i, '');
			const ii = S.imageInfo || {};
			const imageBits = [`${this.fxT('cap.image', 'Image')}: ${ii.attribution ? ii.attribution + ', ' : ''}${facsName}`];
			if (ii.licence) imageBits.push(`${this.fxT('cap.licence', 'licence')}: ${ii.licence}`);
			// jmp takes a space-separated list: all the hit's words
			const jmp = (S.matchIds && S.matchIds.length ? S.matchIds : [S.jumpTok]).filter(Boolean).join(' ');
			const link = S.cid ? pageUrl(Object.assign({ action: 'file', cid: S.cid }, jmp ? { jmp } : {})) : '';
			return [
				[corpus, title].filter(Boolean).join(' — '),
				place.join(', '),
				query ? `${this.fxT('cap.query', 'Query')}: ${query}` : '',
				imageBits.join('; '),
				!ii.licence && m.licence ? `${this.fxT('cap.doclicence', 'Licence of the document')}: ${m.licence}` : '',
				link,
				`flexicorp, ${today()}`,
			].filter(Boolean);
		},

		_facsExportCaptionEl() {
			const overlay = document.getElementById('flexicorp-facs-cutout-overlay');
			return overlay ? overlay.querySelector('.flexicorp-facs-export-caption') : null;
		},

		_facsExportFillCaption() {
			const ta = this._facsExportCaptionEl();
			if (ta && S && !S.captionEdited) ta.value = this.facsExportCaptionLines().join('\n');
		},

		/** The caption as the user left it in the box. */
		_facsExportCaption() {
			const ta = this._facsExportCaptionEl();
			const t = ta ? ta.value : this.facsExportCaptionLines().join('\n');
			return t.split('\n').map((l) => l.trim()).filter(Boolean);
		},

		_facsExportStatus(text) {
			const overlay = document.getElementById('flexicorp-facs-cutout-overlay');
			const el = overlay && overlay.querySelector('.flexicorp-facs-export-status');
			if (el) el.textContent = text || '';
		},

		/**
		 * The region at the image's own pixels on a canvas: this site's image directly, a IIIF image's
		 * region from its server, another site's image when it allows it, else the server's crop.
		 * Throws with the reasons when nothing works.
		 */
		async _facsExportSource(R) {
			const reasons = [];
			const tries = [];
			if (sameOrigin(S.imgUrl)) {
				tries.push(['page image', async () => canvasFrom(S.img, R.x, R.y, R.w, R.h)]);
			} else {
				const base = iiifBase(S.imgUrl);
				if (base) {
					tries.push(['IIIF region', async () => {
						const img = await fetchImage(`${base}/${R.x},${R.y},${R.w},${R.h}/max/0/default.jpg`, { mode: 'cors' });
						return canvasFrom(img, 0, 0, img.naturalWidth, img.naturalHeight);
					}]);
				}
				tries.push(['image', async () => canvasFrom(await fetchImage(S.imgUrl, { mode: 'cors' }), R.x, R.y, R.w, R.h)]);
				tries.push(['server crop', async () => {
					const img = await fetchImage(pageUrl({
						action: this.action || 'flexicorp', ajax: '1', facs_crop: '1', cid: S.cid, facs: S.facs,
						x: String(R.x), y: String(R.y), w: String(R.w), h: String(R.h),
					}), { credentials: 'same-origin' });
					return canvasFrom(img, 0, 0, img.naturalWidth, img.naturalHeight);
				}]);
			}
			for (const [what, run] of tries) {
				try {
					return await run();
				} catch (e) {
					reasons.push(`${what}: ${(e && e.message) || e}`);
				}
			}
			throw new Error(reasons.join('; '));
		},

		/** The crop with the emphasis, at the chosen size: { canvas, R }. */
		async _facsExportCanvas() {
			const R = this.facsExportRegion();
			const src = await this._facsExportSource(R);
			let out = src;
			if (readPrefs().size === 'screen' && src.width > SCREEN_MAX_W) {
				out = document.createElement('canvas');
				out.width = SCREEN_MAX_W;
				out.height = Math.round(src.height * SCREEN_MAX_W / src.width);
				const c = out.getContext('2d');
				c.imageSmoothingQuality = 'high';
				c.drawImage(src, 0, 0, out.width, out.height);
			}
			drawEmphasis(out.getContext('2d'), readPrefs().emphasis, S.rects || [], R, out.width / R.w, out.width, out.height);
			return { canvas: out, R };
		},

		_facsExportBasename() {
			const m = (S && S.meta) || {};
			const parts = [String(S.cid || 'facs').replace(/^xmlfiles\//, '').replace(/\.xml$/i, ''), m.folio, m.line ? `l${m.line}` : '', S.jumpTok];
			return parts.filter(Boolean).join('_').replace(/[^\w.-]+/g, '_').slice(0, 120);
		},

		/** Export failed: no export buttons for this image; admins see why. */
		_facsExportFailed(err) {
			if (!S) return;
			S.exportBroken = true;
			this._facsExportStatus('');
			const overlay = document.getElementById('flexicorp-facs-cutout-overlay');
			if (!overlay) return;
			overlay.querySelectorAll('[data-fx-act="png"], [data-fx-act="svg"]').forEach((b) => { b.hidden = true; });
			// eslint-disable-next-line no-console
			console.warn('[flexicorp] facs export failed', err);
			const note = overlay.querySelector('.flexicorp-facs-export-adminnote');
			if (note && this.isAdmin) {
				let host = '';
				try { host = new URL(S.imgUrl, window.location.href).host; } catch (_) { /* none */ }
				note.textContent = `Admin: this image (${host}) cannot be saved here: its site does not allow it (CORS) and the server crop failed (${(err && err.message) || err}).`;
				note.hidden = false;
			}
		},

		async facsExportPng() {
			if (!S || S.exportBroken) return;
			this._facsExportStatus(this.fxT('preparing', 'Preparing…'));
			try {
				const { canvas } = await this._facsExportCanvas();
				const blob = await new Promise((ok) => canvas.toBlob(ok, 'image/png'));
				const a = document.createElement('a');
				a.href = URL.createObjectURL(blob);
				a.download = `${this._facsExportBasename()}.png`;
				document.body.appendChild(a);
				a.click();
				setTimeout(() => { URL.revokeObjectURL(a.href); a.remove(); }, 0);
				this._facsExportStatus('');
			} catch (e) {
				this._facsExportFailed(e);
			}
		},

		async facsExportSvg() {
			if (!S || S.exportBroken) return;
			const lib = window.ttFlexicorpChartSvg;
			this._facsExportStatus(this.fxT('preparing', 'Preparing…'));
			try {
				// the image with its emphasis, at full size inside; shown at most 1000 wide
				const { canvas } = await this._facsExportCanvas();
				const w = Math.min(1000, canvas.width);
				const h = Math.round(canvas.height * w / canvas.width);
				const href = canvas.toDataURL('image/png');
				const inner = `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 ${w} ${h}" width="${w}" height="${h}"><image href="${href}" x="0" y="0" width="${w}" height="${h}" preserveAspectRatio="none"/></svg>`;
				const caption = this._facsExportCaption();
				const name = `${this._facsExportBasename()}.svg`;
				if (lib && typeof lib.frame === 'function') lib.download(name, lib.frame(inner, { caption }));
				this._facsExportStatus('');
			} catch (e) {
				this._facsExportFailed(e);
			}
		},

		async facsExportCopyCaption() {
			const text = this._facsExportCaption().join('\n');
			try {
				await navigator.clipboard.writeText(text);
				this._facsExportStatus(this.fxT('copied', 'Caption copied'));
			} catch (_) {
				const ta = this._facsExportCaptionEl();
				if (ta) { ta.focus(); ta.select(); }
				this._facsExportStatus(this.fxT('copyhint', 'Press Ctrl+C / ⌘C to copy'));
			}
			setTimeout(() => this._facsExportStatus(''), 2500);
		},

		_facsExportClose() {
			S = null;
		},
	};
};
