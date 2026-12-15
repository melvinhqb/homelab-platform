# Mello assets

Static files of the Mello look, mounted on `/app/public/mello` and served by
Homepage as `/mello/*` (see [docs/runbooks/homepage.md](../../../docs/runbooks/homepage.md)).

| File | Source | Licence |
| --- | --- | --- |
| `favicon.svg`, `apple-touch-icon.png` | Mello design system, level-3 monogram | Personal |
| `source-serif-4-latin-600-normal.woff2` | [Fontsource](https://fontsource.org/fonts/source-serif-4), Latin subset | SIL Open Font License 1.1 |
| `ibm-plex-sans-latin-{400,500,600}-normal.woff2` | [Fontsource](https://fontsource.org/fonts/ibm-plex-sans), Latin subset | SIL Open Font License 1.1 |

A new file here must also be listed in the `homepage-mello` generator of
[`../kustomization.yaml`](../kustomization.yaml).
