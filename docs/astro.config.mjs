// @ts-check
import { defineConfig, fontProviders } from 'astro/config';
import starlight from '@astrojs/starlight';

import mermaid from 'astro-mermaid';
import starlightLinksValidator from 'starlight-links-validator';
import { unified } from '@astrojs/markdown-remark';
import redirects from './redirects.mjs';

// https://astro.build/config
export default defineConfig({
	// Canonical URLs, the sitemap and Open Graph tags are built against this;
	// left unset, all three are either relative or absent.
	site: 'https://den.denful.dev',
	// Old addresses keep working. See redirects.mjs.
	redirects,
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
						{ label: 'What is Den?', slug: 'getting-started/what-is-den' },
						{ label: 'Installation', slug: 'getting-started/installation' },
						{ label: 'Migrating from /etc/nixos', slug: 'getting-started/migrating-from-nixos' },
						{ label: 'Migrating a flake', slug: 'getting-started/migrating-a-flake' },
						{ label: 'Starter templates', slug: 'getting-started/starter-templates' },
						{ label: 'Coming from other setups', slug: 'getting-started/coming-from-other-setups' },
					],
				},
				{
					label: 'Core concepts',
					items: [
						{ label: 'How Den works', slug: 'core-concepts/how-den-works' },
						{ label: 'Hosts, users and homes', slug: 'core-concepts/hosts-users-and-homes' },
						{ label: 'Aspects', slug: 'core-concepts/aspects' },
						{ label: 'Classes', slug: 'core-concepts/classes' },
						{ label: 'Parametric aspects', slug: 'core-concepts/parametric-aspects' },
						{ label: 'Where config lands', slug: 'core-concepts/where-config-lands' },
						{ label: 'Choosing a mechanism', slug: 'core-concepts/choosing-a-mechanism' },
					],
				},
				{
					label: 'Hosts and users',
					items: [
						{ label: 'Declaring hosts and users', slug: 'hosts-and-users/declaring-hosts-and-users' },
						{ label: 'Shared users', slug: 'hosts-and-users/shared-users', badge: { text: 'new', variant: 'success' } },
						{ label: 'Home Manager, hjem and nix-maid', slug: 'hosts-and-users/home-manager' },
						{ label: 'Standalone Home Manager', slug: 'hosts-and-users/standalone-home-manager' },
						{ label: 'Settings between hosts and users', slug: 'hosts-and-users/settings-between-hosts-and-users' },
					],
				},
				{
					label: 'Configure aspects',
					items: [
						{ label: 'Configuring aspects', slug: 'aspects/configuring-aspects' },
						{ label: 'Aspect settings', slug: 'aspects/aspect-settings' },
					],
				},
				{
					label: 'Policies',
					items: [
						{ label: 'Policies', slug: 'policies' },
						{ label: 'Activating policies', slug: 'policies/activating-policies' },
						{ label: 'Resolving scopes', slug: 'policies/resolving-scopes' },
						{ label: 'Receiving content', slug: 'policies/receiving-content' },
						{ label: 'Crossing scopes', slug: 'policies/crossing-scopes' },
					],
				},
				{
					label: 'Sharing data',
					items: [
						{ label: 'Quirks and pipes', slug: 'sharing-data/quirks-and-pipes' },
						{ label: 'Using quirks and pipes', slug: 'sharing-data/using-quirks-and-pipes' },
						{ label: 'Cross-scope pipes', slug: 'sharing-data/cross-scope-pipes' },
						{ label: 'Quirk recipes', slug: 'sharing-data/quirk-recipes' },
					],
				},
				{
					label: 'Packages and outputs',
					items: [
						{ label: 'nixpkgs, overlays and patches', slug: 'packages-and-outputs/nixpkgs' },
						{ label: 'Multiple nixpkgs channels', slug: 'packages-and-outputs/multiple-nixpkgs-channels' },
						{ label: 'Flake outputs', slug: 'packages-and-outputs/flake-outputs' },
					],
				},
				{
					label: 'Fleets and diagrams',
					items: [
						{ label: 'Fleets', slug: 'fleets-and-diagrams/fleets' },
						{ label: 'Diagrams', slug: 'fleets-and-diagrams/diagrams' },
						{ label: 'Visualizing a fleet', slug: 'fleets-and-diagrams/visualizing-a-fleet' },
					],
				},
				{
					label: 'Extending Den',
					items: [
						{ label: 'Custom classes', slug: 'extending-den/custom-classes' },
						{ label: 'Custom class examples', slug: 'extending-den/custom-class-examples' },
						{ label: 'Custom entity kinds', slug: 'extending-den/custom-entity-kinds' },
						{ label: 'Namespaces', slug: 'extending-den/namespaces' },
						{ label: 'Angle-bracket syntax', slug: 'extending-den/angle-bracket-syntax' },
						{ label: 'Library or framework', slug: 'extending-den/library-or-framework' },
					],
				},
				{
					label: 'Examples',
					collapsed: true,
					items: [
						{ label: 'Fleet demo', slug: 'examples/fleet-demo' },
						{ label: 'Kubernetes from a NixOS fleet', slug: 'examples/kubernetes' },
						{ label: 'Access control and environments', slug: 'examples/access-control-and-environments' },
						{ label: 'Disks and impermanence', slug: 'examples/disks-and-impermanence' },
						{ label: 'Terranix demo', slug: 'examples/terranix-demo' },
						{ label: 'Default template', slug: 'examples/default-template' },
						{ label: 'Example template', slug: 'examples/example-template' },
						{ label: 'No-flake template', slug: 'examples/no-flake-template' },
						{ label: 'MicroVM', slug: 'examples/microvm' },
						{ label: 'Flake-parts modules', slug: 'examples/flake-parts-modules' },
						{ label: 'NVF standalone', slug: 'examples/nvf-standalone' },
					],
				},
				{
					label: 'Troubleshooting',
					items: [
						{ label: 'Debugging', slug: 'troubleshooting/debugging' },
						{ label: 'Reporting a bug', slug: 'troubleshooting/reporting-a-bug' },
						{ label: 'CI tests', slug: 'troubleshooting/ci-tests' },
					],
				},
				{
					label: 'Reference',
					items: [
						{ label: 'Overview', slug: 'reference' },
						{ label: 'den.schema', slug: 'reference/schema' },
						{ label: 'den.aspects', slug: 'reference/aspects' },
						{ label: 'den.policies', slug: 'reference/policies' },
						{ label: 'den.quirks', slug: 'reference/quirks' },
						{ label: 'den.lib', slug: 'reference/lib' },
						{ label: 'den.lib.capture', slug: 'reference/lib-capture' },
						{ label: 'Flake outputs and entry points', slug: 'reference/flake-outputs' },
						{ label: 'Glossary', slug: 'reference/glossary' },
					],
				},
				{
					label: 'Batteries',
					collapsed: true,
					items: [
						{ label: 'den.batteries', slug: 'batteries' },
						{ label: 'define-user', slug: 'batteries/define-user' },
						{ label: 'flake-scope', slug: 'batteries/flake-scope' },
						{ label: 'forward', slug: 'batteries/forward' },
						{ label: 'hjem class', slug: 'batteries/hjem-class' },
						{ label: 'homeManager class', slug: 'batteries/home-manager-class' },
						{ label: 'host-aspects', slug: 'batteries/host-aspects' },
						{ label: 'hostname', slug: 'batteries/hostname' },
						{ label: 'import-tree', slug: 'batteries/import-tree' },
						{ label: "inputs'", slug: 'batteries/inputs' },
						{ label: 'insecure', slug: 'batteries/insecure' },
						{ label: 'maid class', slug: 'batteries/maid-class' },
						{ label: 'mutual-provider', slug: 'batteries/mutual-provider' },
						{ label: 'os class', slug: 'batteries/os-class' },
						{ label: 'primary-user', slug: 'batteries/primary-user' },
						{ label: "self'", slug: 'batteries/self' },
						{ label: 'tty-autologin', slug: 'batteries/tty-autologin' },
						{ label: 'unfree', slug: 'batteries/unfree' },
						{ label: 'user class', slug: 'batteries/user-class' },
						{ label: 'user-aspects', slug: 'batteries/user-aspects' },
						{ label: 'user-shell', slug: 'batteries/user-shell' },
						{ label: 'vm-autologin', slug: 'batteries/vm-autologin' },
						{ label: 'wsl class', slug: 'batteries/wsl-class' },
					],
				},
				{
					label: 'Internals',
					collapsed: true,
					items: [
						{ label: 'Resolution pipeline', slug: 'internals/resolution-pipeline' },
						{ label: 'Scope partitioning', slug: 'internals/scope-partitioning' },
						{ label: 'Effects', slug: 'internals/effects' },
						{ label: 'Structural introspection', slug: 'internals/structural-introspection' },
					],
				},
				{
					label: 'Legacy',
					collapsed: true,
					items: [
						{ label: 'Migrating from den.ctx', slug: 'legacy/migrating-from-den-ctx' },
						{ label: 'den.ctx', slug: 'legacy/den-ctx' },
						{ label: 'den.lib (deprecated)', slug: 'legacy/den-lib-deprecated' },
					],
				},
				{
					label: 'Project',
					items: [
						{ label: 'Community', slug: 'project/community' },
						{ label: 'Contributing', slug: 'project/contributing' },
						{ label: 'Maintainers guide', slug: 'project/maintainers' },
						{ label: 'Versioning', slug: 'project/versioning' },
						{ label: "What's changed", slug: 'getting-started/whats-changed' },
						{ label: 'Roadmap', slug: 'project/roadmap' },
						{ label: 'Why Den exists', slug: 'project/why-den-exists' },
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
