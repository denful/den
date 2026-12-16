// @ts-check
import { defineConfig, fontProviders } from 'astro/config';
import starlight from '@astrojs/starlight';

import mermaid from 'astro-mermaid';
import starlightLinksValidator from 'starlight-links-validator';
import { unified } from '@astrojs/markdown-remark';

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
			name: "JetBrains Mono",
			cssVariable: "--font-jetbrains-mono",
			weights: [400, 500, 600],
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
			title: 'Den',
			social: [
        { icon: 'github', label: 'GitHub', href: 'https://github.com/denful/den' }
      ],
			// Kept to one level: a group heading and its pages.
			sidebar: [
				{
					label: 'Getting started',
					items: [
						{ label: 'What is Den?', slug: 'overview' },
						{ label: 'Installation', slug: 'tutorials/minimal' },
						{ label: 'Migrating from configuration.nix', slug: 'guides/from-zero-to-den' },
						{ label: 'Migrating from a flake', slug: 'guides/from-flake-to-den' },
						{ label: 'Starter templates', slug: 'tutorials/overview' },
						{ label: 'Coming from other setups', slug: 'explanation/coming-from' },
					],
				},
				{
					label: 'Core concepts',
					collapsed: true,
					items: [
						{ label: 'How Den works', slug: 'explanation/core-principles' },
						{ label: 'Hosts, users and homes', slug: 'explanation/entities' },
						{ label: 'Aspects', slug: 'explanation/aspects' },
						{ label: 'Classes', slug: 'explanation/class-modules' },
						{ label: 'Parametric aspects', slug: 'explanation/parametric' },
						{ label: 'Where config lands', slug: 'explanation/where-config-lands' },
						{ label: 'Choosing a mechanism', slug: 'explanation/choosing-a-mechanism' },
					],
				},
				{
					label: 'Hosts and users',
					items: [
						{ label: 'Declaring hosts and users', slug: 'guides/declare-hosts' },
						{ label: 'Shared users', slug: 'guides/user-registry', badge: { text: 'new', variant: 'success' } },
						{ label: 'Home Manager, hjem and nix-maid', slug: 'guides/home-manager' },
						{ label: 'Standalone Home Manager', slug: 'guides/standalone-home-manager' },
						{ label: 'Settings between hosts and users', slug: 'guides/mutual' },
					],
				},
				{
					label: 'Configure aspects',
					items: [
						{ label: 'Configuring aspects', slug: 'guides/configure-aspects' },
						{ label: 'Aspect settings', slug: 'guides/aspect-settings' },
					],
				},
				{
					label: 'Policies',
					items: [
						{ label: 'Policies', slug: 'explanation/policies' },
						{ label: 'Activating policies', slug: 'explanation/policy-activation' },
						{ label: 'Resolving scopes', slug: 'explanation/resolving-scopes' },
						{ label: 'Receiving content', slug: 'explanation/receiving-content' },
						{ label: 'Crossing scopes', slug: 'explanation/crossing-scopes' },
					],
				},
				{
					label: 'Sharing data',
					items: [
						{ label: 'Attributes and pipes', slug: 'explanation/attributes-and-pipes' },
						{ label: 'Using attributes and pipes', slug: 'guides/attributes' },
						{ label: 'Typed attributes', slug: 'guides/typed-attributes' },
						{ label: 'Cross-scope pipes', slug: 'guides/cross-scope-pipes' },
						{ label: 'Attribute recipes', slug: 'guides/attribute-recipes' },
					],
				},
				{
					label: 'Packages and outputs',
					items: [
						{ label: 'nixpkgs, overlays and patches', slug: 'guides/nixpkgs' },
						{ label: 'Multiple nixpkgs channels', slug: 'guides/nixpkgs/multi-channel-fleet' },
						{ label: 'Flake outputs', slug: 'guides/flake-outputs' },
					],
				},
				{
					label: 'Fleets and diagrams',
					items: [
						{ label: 'Fleets', slug: 'explanation/fleet' },
						{ label: 'Diagrams', slug: 'explanation/diagrams' },
						{ label: 'Visualizing a fleet', slug: 'tutorials/case-study-diagrams' },
					],
				},
				{
					label: 'Extending Den',
					items: [
						{ label: 'Custom classes', slug: 'guides/custom-classes' },
						{ label: 'Custom class examples', slug: 'guides/custom-class-examples' },
						{ label: 'Custom entity kinds', slug: 'guides/custom-entity-kinds' },
						{ label: 'Namespaces', slug: 'guides/namespaces' },
						{ label: 'Angle-bracket syntax', slug: 'guides/angle-brackets' },
						{ label: 'Library or framework', slug: 'explanation/library-vs-framework' },
					],
				},
				{
					label: 'Examples',
					collapsed: true,
					items: [
						{ label: 'Fleet demo', slug: 'tutorials/fleet-demo' },
						{ label: 'Kubernetes from a NixOS fleet', slug: 'tutorials/case-study-kubernetes' },
						{ label: 'Access control and environments', slug: 'guides/acl-environments' },
						{ label: 'Disks and impermanence', slug: 'tutorials/case-study-disks-impermanence' },
						{ label: 'Terranix demo', slug: 'tutorials/terranix-demo' },
						{ label: 'Default template', slug: 'tutorials/default' },
						{ label: 'Example template', slug: 'tutorials/example' },
						{ label: 'No-flake template', slug: 'tutorials/noflake' },
						{ label: 'MicroVM', slug: 'tutorials/microvm' },
						{ label: 'Flake-parts modules', slug: 'tutorials/flake-parts-modules' },
						{ label: 'Typed attributes', slug: 'tutorials/typed-attributes' },
						{ label: 'NVF standalone', slug: 'tutorials/nvf-standalone' },
					],
				},
				{
					label: 'Troubleshooting',
					items: [
						{ label: 'Debugging', slug: 'guides/debug' },
						{ label: 'Reporting a bug', slug: 'tutorials/bogus' },
						{ label: 'CI tests', slug: 'tutorials/ci' },
					],
				},
				{
					label: 'Reference',
					items: [
						{ label: 'Overview', slug: 'reference' },
						{ label: 'den.schema', slug: 'reference/schema' },
						{ label: 'den.aspects', slug: 'reference/aspects' },
						{ label: 'den.policies', slug: 'reference/policies' },
						{ label: 'den.attributes', slug: 'reference/attributes' },
						{ label: 'den.lib', slug: 'reference/lib' },
						{ label: 'den.lib.capture', slug: 'reference/diag' },
						{ label: 'Flake outputs and entry points', slug: 'reference/output' },
						{ label: 'Glossary', slug: 'reference/glossary' },
					],
				},
				{
					label: 'Batteries',
					collapsed: true,
					items: [
						{ label: 'den.batteries', slug: 'reference/batteries' },
						{ label: 'define-user', slug: 'reference/batteries/define-user' },
						{ label: 'flake-scope', slug: 'reference/batteries/flake-scope' },
						{ label: 'forward', slug: 'reference/batteries/forward' },
						{ label: 'hjem class', slug: 'reference/batteries/hjem-class' },
						{ label: 'homeManager class', slug: 'reference/batteries/home-manager-class' },
						{ label: 'host-aspects', slug: 'reference/batteries/host-aspects' },
						{ label: 'hostname', slug: 'reference/batteries/hostname' },
						{ label: 'import-tree', slug: 'reference/batteries/import-tree' },
						{ label: "inputs'", slug: 'reference/batteries/inputs' },
						{ label: 'insecure', slug: 'reference/batteries/insecure' },
						{ label: 'maid class', slug: 'reference/batteries/maid-class' },
						{ label: 'mutual-provider', slug: 'reference/batteries/mutual-provider' },
						{ label: 'os class', slug: 'reference/batteries/os-class' },
						{ label: 'primary-user', slug: 'reference/batteries/primary-user' },
						{ label: "self'", slug: 'reference/batteries/self' },
						{ label: 'tty-autologin', slug: 'reference/batteries/tty-autologin' },
						{ label: 'unfree', slug: 'reference/batteries/unfree' },
						{ label: 'user class', slug: 'reference/batteries/user-class' },
						{ label: 'user-aspects', slug: 'reference/batteries/user-aspects' },
						{ label: 'user-attributes', slug: 'reference/batteries/user-attributes' },
						{ label: 'user-shell', slug: 'reference/batteries/user-shell' },
						{ label: 'vm-autologin', slug: 'reference/batteries/vm-autologin' },
						{ label: 'wsl class', slug: 'reference/batteries/wsl-class' },
					],
				},
				{
					label: 'Internals',
					collapsed: true,
					items: [
						{ label: 'Resolution pipeline', slug: 'explanation/context-pipeline' },
						{ label: 'Scope partitioning', slug: 'explanation/scope-partitioning' },
						{ label: 'Effects', slug: 'explanation/effects' },
						{ label: 'Structural introspection', slug: 'explanation/structural-introspection' },
					],
				},
				{
					label: 'Legacy',
					collapsed: true,
					items: [
						{ label: 'Migrating from den.ctx', slug: 'guides/migrate-ctx' },
						{ label: 'den.ctx', slug: 'explanation/context-system' },
						{ label: 'den.lib (deprecated)', slug: 'reference/lib-deprecated' },
					],
				},
				{
					label: 'Project',
					items: [
						{ label: 'Community', slug: 'community' },
						{ label: 'Contributing', slug: 'contributing' },
						{ label: 'Maintainers guide', slug: 'maintainers' },
						{ label: 'Versioning', slug: 'releases' },
						{ label: "What's changed", slug: 'whats-changed' },
						{ label: 'Roadmap', slug: 'future' },
						{ label: 'Why Den exists', slug: 'motivation' },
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
				MobileTableOfContents: './src/components/MobileTableOfContents.astro',
			},
			plugins: [
				// A broken cross-reference renders as ordinary text, so nothing on the
				// page says the link went nowhere. Fail the build on one instead.
				starlightLinksValidator({
					errorOnRelativeLinks: false,
					errorOnLocalLinks: false,
					// Homepage sections are rendered by a component, so the validator
					// can't see their ids. The anchor exists on the built page.
					exclude: ['/#pick-your-starting-point'],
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
