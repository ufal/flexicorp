# Extensions: your own result views and functions

A project can add its own result views and functions to flexicorp's search page without changing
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
  `getHitDocLabel(hit)`, `openCorpusContext(hit)`, `isXmlContext()`. Hits have the documented result
  shape (see [Result-Reading.md](Result-Reading.md)).

Extensions run in the browser only. They query through flexicorp (FQS, Pando) like the page itself; an
extension that needs its own server code is a separate, deliberate step (a PHP file in the project, through
TEITOK's project layer), outside this mechanism.

## Example

`examples/extensions/sentence-cards/` in the flexicorp repository: a "Sentence cards" view, one card per
hit with its aligned sentences underneath. Copy its three files into the project's `Scripts/` and `Pages/`
folders and declare it as above.
