// @ts-check
import { defineConfig, fontProviders } from 'astro/config';
import starlight from '@astrojs/starlight';

import mermaid from 'astro-mermaid';
import catppuccin from "@catppuccin/starlight";
import starlightLinksValidator from 'starlight-links-validator';
import { unified } from '@astrojs/markdown-remark';
import { wholeTokenTextMarkers } from './src/ec-whole-token-markers.mjs';

// Match the mockup's code panels in both page themes.
const mockupCodeThemes = /** @type {const} */ (['dark', 'light']).map((type) => ({
	name: `den-mockup-${type}`,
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

// https://astro.build/config
export default defineConfig({
	// Canonical URLs, the sitemap and Open Graph tags are built against this;
	// left unset, all three are either relative or absent.
	site: 'https://den.denful.dev',
	// Sätteri is Astro's default processor; the remark pipeline is opted into
	// explicitly, as gen's site does, so both sites render markdown the same way
	// and remark plugins (astro-mermaid's included) run on it.
	markdown: {
		processor: unified(),
	},
	// Weights must cover every weight the stylesheets request. Without them
	// only 400 is fetched and the browser synthesises bold by thickening the
	// 400 glyphs, which reads as blur — most visibly in the sidebar.
	fonts: [
		{
			provider: fontProviders.google(),
			name: "Inter",
			cssVariable: "--font-inter",
			weights: [400, 500, 600, 700, 800],
			styles: ["normal"],
		},
		{
			provider: fontProviders.google(),
			name: "Victor Mono",
			cssVariable: "--font-victor-mono",
			weights: [400, 600, 700],
			styles: ["normal", "italic"],
		},
		{
			provider: fontProviders.google(),
			name: "JetBrains Mono",
			cssVariable: "--font-jetbrains-mono",
			weights: [400, 600],
			styles: ["normal", "italic"],
		},
	],
	integrations: [
		// Diagrams read the site palette instead of carrying their own scheme.
		// autoTheme only picks between mermaid's 'default' and 'dark', so it is
		// off and the 'base' theme is styled through themeCSS: the SVG resolves
		// --sl-color-* at paint time and follows the light/dark switch with no
		// re-render.
		mermaid({
			theme: 'base',
			autoTheme: false,
			mermaidConfig: {
				themeCSS: [
					'.node rect, .node circle, .node ellipse, .node polygon, .node path {',
					'  fill: color-mix(in srgb, var(--sl-color-accent) 12%, var(--sl-color-bg)) !important;',
					'  stroke: color-mix(in srgb, var(--sl-color-accent) 55%, transparent) !important;',
					'}',
					'.node .label, .nodeLabel, .node text { color: var(--sl-color-white) !important; fill: var(--sl-color-white) !important; }',
					'.edgePath .path, .flowchart-link, .messageLine0, .messageLine1 { stroke: var(--sl-color-gray-3) !important; }',
					'.arrowheadPath, marker path, defs marker path { fill: var(--sl-color-gray-3) !important; stroke: none !important; }',
					'.edgeLabel, .edgeLabel p { background: var(--sl-color-bg) !important; color: var(--sl-color-gray-2) !important; fill: var(--sl-color-bg) !important; }',
					'.edgeLabel .label text, .edgeLabel text { fill: var(--sl-color-gray-2) !important; }',
					'.cluster rect { fill: color-mix(in srgb, var(--sl-color-accent) 5%, var(--sl-color-bg)) !important; stroke: var(--sl-color-hairline-light) !important; }',
					'.cluster text, .cluster .label { fill: var(--sl-color-gray-2) !important; color: var(--sl-color-gray-2) !important; }',
				].join('\n'),
			},
		}),
		starlight({
			title: 'den',
			expressiveCode: {
				themes: mockupCodeThemes,
				plugins: [wholeTokenTextMarkers()],
			},
			social: [
        { icon: 'github', label: 'GitHub', href: 'https://github.com/denful/den' }
      ],
			// Starlight's own sidebar: a collapsible tree, as on gen's site. A tab
			// switcher used to live here, where picking a tab silently replaced the
			// panel below it.
			sidebar: [
				{
					label: 'Start',
					items: [
						{ label: 'Overview', slug: 'overview' },
						{ label: 'Why Den?', slug: 'motivation' },
						{ label: 'Coming from...', slug: 'explanation/coming-from' },
						{ label: 'From Zero to Den', slug: 'guides/from-zero-to-den' },
						{ label: 'From Flake to Den', slug: 'guides/from-flake-to-den' },
						{ label: 'Migrating from den.ctx', slug: 'guides/migrate-ctx', badge: { text: 'legacy', variant: 'note' } },
						{ label: "What's Changed in Den", slug: 'whats-changed' },
					],
				},
				{
					label: 'Understand',
					items: [
						{ label: 'Understand overview', slug: 'explanation' },
						{ label: 'Core Principles', slug: 'explanation/core-principles' },
						{ label: 'Where Does My Config Land?', slug: 'explanation/where-config-lands' },
						{ label: 'Choosing a Mechanism', slug: 'explanation/choosing-a-mechanism' },
						{
							label: 'Building blocks',
							collapsed: false,
							items: [
								{ label: 'Entities & Schema', slug: 'explanation/entities' },
								{ label: 'Aspects & Functors', slug: 'explanation/aspects' },
								{ label: 'Class Modules', slug: 'explanation/class-modules' },
								{ label: 'Parametric Aspects', slug: 'explanation/parametric' },
							],
						},
						{
							label: 'Moving content',
							collapsed: false,
							items: [
								{ label: 'Policies', slug: 'explanation/policies' },
								{ label: 'Policy Activation', slug: 'explanation/policy-activation' },
								{ label: 'Resolving Scopes', slug: 'explanation/resolving-scopes' },
								{ label: 'Receiving Content', slug: 'explanation/receiving-content' },
								{ label: 'Crossing Scopes', slug: 'explanation/crossing-scopes' },
							],
						},
						{
							label: 'Data flow',
							collapsed: false,
							items: [
								{ label: 'Quirks & Pipes', slug: 'explanation/quirks-and-pipes' },
								{ label: 'Fleets & Multi-Host', slug: 'explanation/fleet' },
							],
						},
						{
							label: 'Internals',
							collapsed: true,
							items: [
								{ label: 'Resolution Pipeline', slug: 'explanation/context-pipeline' },
								{ label: 'Scope Partitioning', slug: 'explanation/scope-partitioning', badge: { text: 'advanced', variant: 'caution' } },
								{ label: 'ABC on Den Effects', slug: 'explanation/effects', badge: { text: 'advanced', variant: 'caution' } },
								{ label: 'Structural Introspection', slug: 'explanation/structural-introspection', badge: { text: 'advanced', variant: 'caution' } },
								{ label: 'Library vs Framework', slug: 'explanation/library-vs-framework', badge: { text: 'advanced', variant: 'caution' } },
							],
						},
					],
				},
				{
					label: 'Build',
					items: [
						{ label: 'Guides overview', slug: 'guides' },
						{
							label: 'Hosts, users & homes',
							collapsed: false,
							items: [
								{ label: 'Declare Hosts & Users', slug: 'guides/declare-hosts' },
								{ label: 'Shared Users', slug: 'guides/user-registry', badge: { text: 'new', variant: 'success' } },
								{ label: 'Home Environments', slug: 'guides/home-manager' },
								{ label: 'Standalone Home Manager', slug: 'guides/standalone-home-manager' },
								{ label: 'Host↔User Mutual Config', slug: 'guides/mutual' },
							],
						},
						{
							label: 'Aspects',
							collapsed: false,
							items: [
								{ label: 'Configure Aspects', slug: 'guides/configure-aspects' },
								{ label: 'Aspect Settings', slug: 'guides/aspect-settings' },
								{ label: 'Use Batteries', slug: 'guides/batteries' },
							],
						},
						{
							label: 'Data between aspects',
							collapsed: false,
							items: [
								{ label: 'Quirks & Pipes', slug: 'guides/quirks' },
								{ label: 'Cross-Scope Pipes', slug: 'guides/quirks-cross-scope' },
								{ label: 'Quirk Recipes', slug: 'guides/quirk-recipes' },
							],
						},
						{
							label: 'Packages & outputs',
							collapsed: false,
							items: [
								{ label: 'nixpkgs: Overlays, Channels and Patches', slug: 'guides/nixpkgs' },
								{ label: 'Multi-channel Fleet', slug: 'guides/nixpkgs/multi-channel-fleet' },
								{ label: 'Flake Outputs from Aspects', slug: 'guides/flake-outputs' },
							],
						},
						{
							label: 'Extend',
							collapsed: true,
							items: [
								{ label: 'Custom Nix Classes', slug: 'guides/custom-classes' },
								{ label: 'Custom Class Examples', slug: 'guides/custom-class-examples' },
								{ label: 'Define Your Own Entity Kind', slug: 'guides/custom-entity-kinds' },
								{ label: 'Share with Namespaces', slug: 'guides/namespaces' },
								{ label: 'Angle Brackets Syntax', slug: 'guides/angle-brackets' },
							],
						},
						{
							label: 'Troubleshooting',
							collapsed: true,
							items: [
								{ label: 'Debug Configurations', slug: 'guides/debug' },
								{ label: 'Bug Reproduction', slug: 'tutorials/bogus' },
							],
						},
					],
				},
				{
					label: 'Examples',
					items: [
						{ label: 'Templates & Examples', slug: 'tutorials/overview' },
						{
							label: 'Starter templates',
							collapsed: false,
							items: [
								{ label: 'Minimal', slug: 'tutorials/minimal' },
								{ label: 'Default', slug: 'tutorials/default' },
								{ label: 'No-Flake', slug: 'tutorials/noflake' },
								{ label: 'Example', slug: 'tutorials/example' },
								{ label: 'MicroVM', slug: 'tutorials/microvm' },
								{ label: 'Flake Parts Modules', slug: 'tutorials/flake-parts-modules' },
								{ label: 'NVF Standalone', slug: 'tutorials/nvf-standalone' },
							],
						},
						{
							label: 'Demos',
							collapsed: false,
							items: [
								{ label: 'Fleet Demo', slug: 'tutorials/fleet-demo' },
								{ label: 'Terranix Demo', slug: 'tutorials/terranix-demo' },
							],
						},
						{
							label: 'Case studies',
							collapsed: false,
							items: [
								{ label: 'Kubernetes from a NixOS Fleet', slug: 'tutorials/case-study-kubernetes' },
								{ label: 'Access Control & Environments', slug: 'guides/acl-environments' },
								{ label: 'Disks & Impermanence', slug: 'tutorials/case-study-disks-impermanence' },
							],
						},
						{ label: 'CI Tests', slug: 'tutorials/ci' },
					],
				},
				{
					label: 'Diagrams',
					collapsed: true,
					items: [
						{ label: 'Diagrams Guide', slug: 'explanation/diagrams' },
						{ label: 'Case Study: Visualising a Fleet', slug: 'tutorials/case-study-diagrams' },
						{ label: 'den.lib.capture & den-diagram', slug: 'reference/diag' },
					],
				},
				{
					label: 'Reference',
					items: [
						{ label: 'Reference overview', slug: 'reference' },
						{ label: 'Glossary', slug: 'reference/glossary' },
						{ label: 'den.schema', slug: 'reference/schema' },
						{ label: 'den.aspects', slug: 'reference/aspects' },
						{
							label: 'Batteries',
							collapsed: true,
							items: [
								{ label: 'den.batteries', slug: 'reference/batteries' },
								{ label: 'define-user', slug: 'reference/batteries/define-user' },
								{ label: 'hostname', slug: 'reference/batteries/hostname' },
								{ label: 'os class', slug: 'reference/batteries/os-class' },
								{ label: 'user class', slug: 'reference/batteries/user-class' },
								{ label: 'primary-user', slug: 'reference/batteries/primary-user' },
								{ label: 'user-shell', slug: 'reference/batteries/user-shell' },
								{ label: 'mutual-provider', slug: 'reference/batteries/mutual-provider' },
								{ label: 'host-aspects', slug: 'reference/batteries/host-aspects' },
								{ label: 'user-aspects', slug: 'reference/batteries/user-aspects' },
								{ label: 'user-quirks', slug: 'reference/batteries/user-quirks' },
								{ label: 'tty-autologin', slug: 'reference/batteries/tty-autologin' },
								{ label: 'vm-autologin', slug: 'reference/batteries/vm-autologin' },
								{ label: 'wsl class', slug: 'reference/batteries/wsl-class' },
								{ label: 'forward', slug: 'reference/batteries/forward' },
								{ label: 'import-tree', slug: 'reference/batteries/import-tree' },
								{ label: 'flake-scope', slug: 'reference/batteries/flake-scope' },
								{ label: 'homeManager class', slug: 'reference/batteries/home-manager-class' },
								{ label: 'hjem class', slug: 'reference/batteries/hjem-class' },
								{ label: 'maid class', slug: 'reference/batteries/maid-class' },
								{ label: 'unfree', slug: 'reference/batteries/unfree' },
								{ label: 'insecure', slug: 'reference/batteries/insecure' },
								{ label: "inputs'", slug: 'reference/batteries/inputs' },
								{ label: "self'", slug: 'reference/batteries/self' },
							],
						},
						{ label: 'den.quirks', slug: 'reference/quirks' },
						{ label: 'den.policies', slug: 'reference/policies' },
						{ label: 'den.lib', slug: 'reference/lib' },
						{ label: 'flake.* & entry points', slug: 'reference/output' },
						{
							label: 'Compatibility',
							collapsed: true,
							items: [
								{ label: 'den.ctx (compat)', slug: 'explanation/context-system', badge: { text: 'legacy', variant: 'note' } },
								{ label: 'den.lib (deprecated)', slug: 'reference/lib-deprecated', badge: { text: 'legacy', variant: 'note' } },
							],
						},
					],
				},
				{
					label: 'Project',
					collapsed: true,
					items: [
						{ label: 'Versioning', slug: 'releases' },
						{ label: 'Future: den on gen', slug: 'future' },
						{ label: 'Community', slug: 'community' },
						{ label: 'Contributors Guide', slug: 'contributing' },
						{ label: 'Maintainers Guide', slug: 'maintainers' },
					],
				},
			],
			components: {
				Head: './src/components/Head.astro',
				Header: './src/components/Header.astro',
				Footer: './src/components/Footer.astro',
				SocialIcons: './src/components/SocialIcons.astro',
				PageFrame: './src/components/PageFrame.astro',
				Hero: './src/components/Hero.astro',
			},
			plugins: [
				// A broken cross-reference renders as ordinary text, so nothing on the
				// page says the link went nowhere. Fail the build on one instead.
				starlightLinksValidator({
					errorOnRelativeLinks: false,
					errorOnLocalLinks: false,
				}),
				catppuccin({
					dark: { flavor: "macchiato", accent: "mauve" },
					light: { flavor: "latte", accent: "mauve" },
				}),
			],
			editLink: {
				baseUrl: 'https://github.com/denful/den/edit/main/docs/',
			},
			customCss: [
				'./src/styles/layout.css',
				'./src/styles/custom.css'
			],
		}),
	],
});
