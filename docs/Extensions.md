# Extensions: your own result views, hit actions, charts, token marks and functions

A project can add its own result views, actions on each hit, frequency charts, marks on tokens and functions to flexicorp's search page without changing
flexicorp's files. An extension is a script (and optionally a stylesheet and a view template) that the
project declares in its settings.

> **Extensions are not part of flexicorp.** They use flexicorp's public helpers, which are kept stable,
> but an update can still break them. Admins see which extensions are active on the search page;
> adding `?noext=1` to the page's address turns them all off (for checking whether a problem comes from
> an extension).

## Declaring an extension

In the project's `Resources/settings.xml` (or the shared project's, for all projects):

```xml
<flexicorp>
  <extensions>
    <item key="cards" src="Scripts/sentence_cards.js" css="Scripts/sentence_cards.css" template="Pages/sentence_cards.html"/>
  </extensions>
</flexicorp>
```

- `key`: the extension's id (lowercase letters, digits, `-`, `_`); the script registers itself under it.
- `src`: the script. A relative address is relative to the project's page, so `Scripts/x.js` is the
  project's `Scripts` folder; an absolute address (`/teitok/...`, `https://...`) is used as it is.
- `css` (optional): a stylesheet, addressed the same way.
- `template` (optional): the markup of the extension's view: a file in the project (relative to it) or in
  the shared project. Files elsewhere, and paths with `..`, are not read.

## Writing one

The script registers the extension:

```js
window.ttFlexicorpExtensions.register({
  id: 'cards',
  label: 'Sentence cards',
  views: [{ key: 'cards', label: 'Sentence cards' }],   // offered under Display
  methods() {
    return {
      cardsRows() {
        return this.getMergedSearchHits().map((hit, i) => ({
          key: 'card:' + i, hit, aligned: this.getGroupedAlignedCompanions(hit),
        }));
      },
    };
  },
});
```

- **Views** appear in the Display select after flexicorp's own; Auto never picks them. While one is chosen,
  flexicorp's views are hidden and the extension's template is shown (Alpine.js markup, like flexicorp's
  own page). `searchExtensionViewKey()` tells an extension with several views which one is chosen.
- **Methods** are added to the page's state and can be used in the template. A name flexicorp (or an
  earlier extension) already uses is refused and reported: an extension adds, it never replaces. Each
  method runs in an error guard: an exception is logged in the browser console and the page goes on.
- **Public helpers** to build on: `getMergedSearchHits()` (the hits of the page),
  `getRenderedXmlContext(hit[, 'source'|'target'])` (a hit's context as TEITOK XML, highlighted),
  `getGroupedAlignedCompanions(hit)` (its aligned partners, for an aligned query), `getHitDocUrl(hit)`,
  `getHitDocLabel(hit)`, `getHitMatchTokens(hit)` (the matched tokens as `{id, text, atts}`, with the
  corpus's attributes: lemma, upos …), `openCorpusContext(hit)`, `isXmlContext()`. Hits have the documented result
  shape (see [Result-Reading.md](Result-Reading.md)).

### Actions on each hit

`hitActions` adds links or buttons after each hit's *Context* link, in the Grouped, Table and KWIC views
(send the hit to a tool of your own, look a word up, copy a citation …):

```js
window.ttFlexicorpExtensions.register({
  id: 'hitactions',
  hitActions: [
    { key: 'cite', label: 'Cite', title: 'Copy a citation of this hit',
      show(hit, ctx) { return true; },          // optional: true where the action applies (shown everywhere without it)
      run(hit, ctx) { /* … */ } },              // run on click
    { key: 'dict', label: 'Dictionary',
      href(hit, ctx) { return 'https://…'; } }, // or a link, opened in a new tab
  ],
});
```

- `key` (lowercase letters, digits, `-`, `_`), `label` and either `href` or `run` are needed; an action
  without them is not added, and admins see that in the note on the page.
- `href(hit, ctx)` gives an address: `http(s)` or relative to the page (other kinds of address are not
  used). `run(hit, ctx)` is called on a click when there is no address.
- `ctx.app` is the page's state, with the public helpers below; `ctx.view` is the view shown (`grouped`,
  `table`, `kwic`, `anchor_kwic`).
- The actions are on the hits themselves; their aligned partners are in `ctx.app.getGroupedAlignedCompanions(hit)`.
- Each function runs in the error guard: one that fails is logged, and the action is left out (`show`) or does nothing.

### Charts of frequencies

`charts` adds views to *Stats → Frequency*, after flexicorp's own (Table, bars, Sankey, Word tree …):

```js
window.ttFlexicorpExtensions.register({
  id: 'treemap',
  charts: [{
    key: 'treemap', label: 'Treemap', title: 'Each value as a rectangle …',
    available(data, ctx) { return data.compare.length === 0; },   // optional: true where the chart fits the rows
    render(box, data, ctx) { /* draw into box */ return 'A note under the chart'; },
  }],
});
```

- `render(box, data, ctx)` draws into `box`, an empty element as wide as the panel, each time the chart is
  chosen or the rows change. Draw SVG: the panel's *SVG* button downloads the `<svg>` in the box, with a
  caption. A string it returns is shown under the chart (how to read it, what was left out).
- `available(data, ctx)`: the button is shown only where it returns `true` (no `available`: always).
- `data` (also `ctx.app.frequencyChartData()`): `query`, `fields` (as shown), `rawFields` (as the engine
  names them), `compare` (the compared queries, `[]` without), `total`, and `rows`: one per value,
  `{values, count, ipm, pct, queries}`; `values` has one entry per field, `ipm` and `pct` are `null` where
  unknown, `queries` holds each compared query's count. The rows are those of the table, with its filter.
  Read it; do not change it.
- A chart chosen in a shared link is restored when the extension is there; otherwise the table is shown.

### Marks on tokens

`tokenMarks` marks tokens in the hits' contexts (Grouped, Table and KWIC), for the project's stylesheet to
show: proper names, words from a list of your own, tokens whose annotation needs checking …

```js
window.ttFlexicorpExtensions.register({
  id: 'tokenmarks',
  tokenMarks: [
    { key: 'propn', mark(token, hit, ctx) { return token.atts.upos === 'PROPN'; } },
  ],
});
```

```css
tok[data-x-propn] { text-decoration: underline; }
```

- `mark(token, hit, ctx)` is asked for each token of a context when the context is drawn. `token` is
  `{id, text, atts, match}`: `atts` holds the corpus's attributes (lemma, upos …), `match` says whether the
  token is part of the hit. Return `true` to set `data-x-KEY="1"` on the token, a string to set it to that
  string (for a stylesheet that tells values apart: `tok[data-x-level="a1"]`), anything else for no mark.
- The look goes in the extension's stylesheet (`css="…"`), by the attribute. Do not use classes: flexicorp
  and TEITOK's token display set them.
- A key is used by one mark only; a second mark with the same key is not added.
- Marks are made when a context is drawn and kept with it: a mark that should change (a choice the user
  makes) is better made with a check box of your own and a stylesheet rule that depends on it.

Extensions run in the browser only. They query through flexicorp (FQS, Pando) like the page itself; an
extension that needs its own server code is a separate, deliberate step (a PHP file in the project, through
TEITOK's project layer), outside this mechanism.

## Examples

In the flexicorp repository:

- `examples/extensions/sentence-cards/`: a "Sentence cards" view, one card per hit with its aligned
  sentences underneath. Copy its three files into the project's `Scripts/` and `Pages/` folders and
  declare it as above.
- `examples/extensions/treemap-chart/`: a *Treemap* view of the frequency rows (a second field nested in
  the first). Copy `treemap_chart.js` into `Scripts/` and declare it with
  `<item key="treemap" src="Scripts/treemap_chart.js"/>`.
- `examples/extensions/token-marks/`: proper names underlined, tokens without a lemma marked for checking.
  Copy `token_marks.js` and `token_marks.css` into `Scripts/` and declare them with
  `<item key="tokenmarks" src="Scripts/token_marks.js" css="Scripts/token_marks.css"/>`.
- `examples/extensions/hit-actions/`: two hit actions, *Cite* (copies a citation of the hit) and
  *Wiktionary* (looks a one-word hit up). Copy `hit_actions.js` into the project's `Scripts/` folder and
  declare it with `<item key="hitactions" src="Scripts/hit_actions.js"/>`.
