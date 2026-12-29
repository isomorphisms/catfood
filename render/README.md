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
