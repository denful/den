// @ts-check
// Expressive Code options live here so Starlight's <Code> component, used on the
// homepage, can load them. It can't read the custom marker plugin from
// astro.config.mjs.
import { defineEcConfig } from '@astrojs/starlight/expressive-code';
import { wholeTokenTextMarkers } from './src/ec-whole-token-markers.mjs';
import { noCopyOnOutput } from './src/ec-no-copy.mjs';

// Dark code panels in both page themes.
const codeThemes = /** @type {const} */ (['dark', 'light']).map((type) => ({
	name: `den-${type}`,
	type,
	colors: {
		'editor.background': type === 'dark' ? '#080b11' : '#0e1420',
		'editor.foreground': '#d6dce8',
	},
	settings: [
		{ scope: ['keyword', 'storage', 'constant'], settings: { foreground: '#8fb0ff' } },
		{ scope: ['variable', 'entity.name.function'], settings: { foreground: '#7dd3c0' } },
		{ scope: ['string'], settings: { foreground: '#a6d189' } },
		{ scope: ['comment'], settings: { foreground: '#747e92', fontStyle: 'italic' } },
		{ scope: ['punctuation'], settings: { foreground: '#9aa4b6' } },
	],
}));

export default defineEcConfig({
	themes: codeThemes,
	plugins: [wholeTokenTextMarkers(), noCopyOnOutput()],
	styleOverrides: {
		frames: {
			// The light code theme would draw the dots dark on the dark title bar.
			terminalTitlebarDotsForeground: '#d6dce8',
			terminalTitlebarDotsOpacity: '0.4',
		},
	},
});
