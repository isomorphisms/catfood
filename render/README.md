# Static browser delivery

`catfood render list` reports every workbench tool plus Grease. A declared
route means a file map exists. An undeclared tool may still have a web port
elsewhere. Neither state asserts that an app ran or that a URL is live.

On a Linux workbench, use `catfood render TOOL COMMIT ABSOLUTE_DESTINATION`.
Choose the full 40-character commit at the head of a checkout reported by
`catfood where TOOL`. Choose a new directory with an existing parent.
Staging uses Git objects at that commit. Local edits never enter the output.
The command emits one tab-separated row per file with the tool, commit,
public path and SHA-256. Save the receipt outside the web root.

Each map is named for a tool in the inventory. Each line has a repository
file, a tab and its path relative to the public directory. Include exactly
one index.html and every resource it needs. Use ordinary files, relative
references and paths whose segments start with a letter, digit or underscore.
Only letters, digits, underscores, dots and dashes are supported within
segments. Code from the application is never executed during staging.

For a site containing several apps, stage each into a different directory
under the same public root. The host chooses that directory name. Serve the
result with an ordinary HTTPS static server or localhost. No GitHub API,
host name or URL prefix is part of a route. Browser features and fallbacks
belong to the application. Test after relocating the directory, including
under a nested prefix, before deploying.

| Tool | Browser application |
| --- | --- |
| wegert | Interactive zeros and poles, WebGPU with WebGL 2 fallback |
| L | Modular-form prototype on Canvas 2D, separate from the Android Dirichlet application |
| Cayley | Pattern editor with the two bundled SVG examples, separate from the full Group Explorer |
| analytic-continuation | [Holomorphic](https://github.com/isomorphismes/holomorphic/tree/e494bbf0d282fa5ace467b276e8e843d2fc144a2) with movable zeros, poles and 24 orbiting poles |
| indras-pearls | [Indra’s Pearls](https://github.com/isomorphismes/indras-pearls/tree/e23ec43ccb5c0e49ce2974913271b067d9a0a815) with Maskit, feedback and trace controls |

Holomorphic and Indra’s Pearls each keep the entire browser app in one
`index.html` on `gh-pages`. The links above identify tested snapshots.
Keep your normal workbench checkout and register a separate checkout of
the desired snapshot with `catfood register TOOL other ABSOLUTE_PATH`.
Pass that checkout’s full commit to `catfood render`. The two projects’
regular development branches lack the standalone file.

To check a relocated copy, open it with `?renderer=webgpu` and again with
`?renderer=webgl2`. Check the displayed renderer and disconnect the network
after loading. Pause Holomorphic, add a pole and undo it. In Indra’s Pearls,
change the real part of μ from 0.99 to 1.00 and press Reset. In both cases
the formula and portrait should change and return to their original state.
