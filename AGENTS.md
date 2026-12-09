# Guidance for AI assistants working on flexicorp

flexicorp is the corpus search interface for TEITOK: a search page with result views, statistics and
analysis tools (`teitok_modules/`), plus a Python package (`flexicorp/`). This file is for changes made in a
copy, a fork or a TEITOK installation of flexicorp for local needs. The maintainers' own development follows
the project's conventions instead.

## The one rule

Do not change flexicorp's own files for a local need: not in this repository, and not as copies placed in a
TEITOK project. They are replaced on every update. An edited file loses your change or conflicts with the
update, and a copy in a project folder hides every later fix to that file without warning. Put the change in an
extension point (below); it keeps working across updates.

## Where your change goes

| You want to… | Do this | Lives in | Start from |
|---|---|---|---|
| Show search results another way (cards, a compact line, a different layout, extra info per hit) | A flexicorp **extension** with its own view, offered under *Display* | The project's `Scripts/` and `Pages/`, declared in `Resources/settings.xml` | [docs/Extensions.md](docs/Extensions.md), `examples/extensions/sentence-cards/` |
| Mark tokens in the results (names, words from your own list, annotation to check) | An **extension** with `tokenMarks`: a `data-x-…` attribute on the tokens, styled by the extension's CSS | Same | [docs/Extensions.md](docs/Extensions.md) (Marks on tokens), `examples/extensions/token-marks/` |
| Show frequencies another way (a treemap, a map of your own, a chart your field uses) | An **extension** with `charts`: a view of *Stats → Frequency* drawn from the frequency rows | Same | [docs/Extensions.md](docs/Extensions.md) (Charts of frequencies), `examples/extensions/treemap-chart/` |
| Add something to do with each hit (send it to a tool, look a word up, copy a citation) | An **extension** with `hitActions`: a link or button after each hit's Context link | Same | [docs/Extensions.md](docs/Extensions.md) (Actions on each hit), `examples/extensions/hit-actions/` |
| Add a button, a computed value or a small function to the search page | An **extension** with `methods()` only (no view) | Same | Same |
| Classify hits with your own categories or values | The **Classify** tool (custom layers) that flexicorp already has: no code needed | Project data | The *Classify* link next to a result |
| Change wording, colours, fonts | Project CSS loaded by an extension (`css="…"`), or the project's own TEITOK stylesheet | The project's `Scripts/` | `examples/extensions/sentence-cards/sentence_cards.css` |
| Server-side code for a project-specific feature | A **separate** TEITOK page (`index.php?action=yourpage`) in the project's `Sources/`, which your extension calls | The project | TEITOK's documentation on project pages |
| Change how a result is read or add a field to hits | Do not; ask for it (see "If nothing fits"). The result shape is a contract | — | [docs/Result-Reading.md](docs/Result-Reading.md) |

An extension adds; it never replaces. A method name that flexicorp already uses is refused and reported in the
browser console. If you feel you need to replace a flexicorp function, you are missing a hook: see the last
section.

## Belongs in another repository

| You want to… | Repository |
|---|---|
| A new search engine, query language or query operator | FQS (engine adapters) or pando (the query engine), not flexicorp |
| Different search results (counts, matching, sorting) | pando; flexicorp only shows what the engine returns |
| Read or show aligned (parallel) documents side by side | parallel-worlds |
| Tag, lemmatise or parse texts | flexipipe |
| Convert files into TEITOK | flexiconv |

## Use these, do not re-implement them

Your extension's methods run with the search page's state as `this`. Build on these helpers rather than reading
the page or the server response yourself:

- `getMergedSearchHits()`: the hits on the current page, in the documented hit shape.
- `getRenderedXmlContext(hit[, 'source'|'target'])`: a hit's context as TEITOK XML, with the hit highlighted.
- `getGroupedAlignedCompanions(hit)`: the aligned partners of a hit, for an aligned query.
- `getHitDocUrl(hit)`, `getHitDocLabel(hit)`: link and label of the hit's document.
- `frequencyChartData()`: the frequency rows of *Stats → Frequency* as `{fields, compare, total, rows: [{values, count, ipm, pct, queries}]}`.
- `getHitMatchTokens(hit)`: the matched tokens as `{id, text, atts}` (lemma, upos … in `atts`), whatever the engine.
- `openCorpusContext(hit)`: open the hit in its document.
- `isXmlContext()`: whether contexts come as XML.
- `searchExtensionViewKey()`: which of your extension's views is chosen.

Do not write your own: search request (the page runs the query), result parser (`fc_result.php` is the one
reader), hit highlighting (`fc_highlight.js`), document links, or token rendering.

## Do not edit

- `teitok_modules/*`: flexicorp core, installed into TEITOK's modules layer and replaced on every update.
  This includes `flexicorp.js`, `flexicorp-template.html`, `fc_*.js`, `fc_*.php`, `flexicorp.css`.
- `docs/Result-Reading.md` and `teitok_modules/fc_result.php`: the contract between the engines and the page.
- Copies of any of these in a TEITOK project's `Sources/`, `Scripts/` or `Pages/`: remove them and use an
  extension instead.

## House rules

- **One job per file, small functions.** An extension is a few small files, not one large page. If it grows
  past a few hundred lines, split it.
- **Queries go to the engine as the user typed them.** Never rewrite, expand or "fix" a user's query.
- **Interface texts say what users can do.** No "not yet" or "coming soon"; limitations go in a short note for
  admins only.
- **No new libraries from the internet at run time** unless the project already uses them.

## Checking your change

- As an admin, the search page shows a note naming the extensions that are active.
- Add `?noext=1` to the page's address to switch all extensions off. If a problem disappears, it comes from an
  extension.
- An exception in an extension method is caught and logged in the browser console; the page goes on. Check the
  console after every change.
- Test with a flexicorp update in mind: your files should not need any change when flexicorp's files are
  replaced.

## If nothing fits

Build it as an extension anyway, as small as possible, and do not patch flexicorp's files to make it fit. Then
open an issue at https://github.com/ufal/flexicorp/issues that names the hook you were missing ("I needed X to
be able to Y"). We add hooks for what people actually need.
