/**
 * Example flexicorp extension (dev/EXTENSIONS-PLAN.md, docs/Extensions.md): a "Sentence cards" view,
 * one card per hit with its aligned sentences underneath (when the query aligns), built only on
 * flexicorp's public helpers. Copy this folder into a project and declare it in the settings:
 *   <flexicorp><extensions><item key="cards" src="Scripts/sentence_cards.js" css="Scripts/sentence_cards.css" template="Pages/sentence_cards.html"/></extensions></flexicorp>
 */
window.ttFlexicorpExtensions.register({
	id: 'cards',
	label: 'Sentence cards',
	views: [{ key: 'cards', label: 'Sentence cards' }],
	methods() {
		return {
			/** The hits of the page, each with its aligned sentences (none for an unaligned query). */
			cardsRows() {
				return this.getMergedSearchHits().map((hit, i) => ({
					key: 'card:' + i,
					hit,
					aligned: this.getGroupedAlignedCompanions(hit),
				}));
			},
		};
	},
});
