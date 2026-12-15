// Old pages that no longer exist, and where their readers should go. Every
// other page keeps its address. src/pages/[...redirect].astro builds one page
// per entry, which keeps a link's #anchor on the new page.
export default {
	// A page that only pointed to the batteries reference.
	'/guides/batteries': '/reference/batteries/',
	// `den.quirks` was renamed `den.attributes`; the pages moved with it.
	'/explanation/quirks-and-pipes': '/explanation/attributes-and-pipes/',
	'/guides/quirks': '/guides/attributes/',
	'/guides/quirks-cross-scope': '/guides/cross-scope-pipes/',
	'/guides/quirk-recipes': '/guides/attribute-recipes/',
	'/reference/quirks': '/reference/attributes/',
	'/reference/batteries/user-quirks': '/reference/batteries/user-attributes/',
};
