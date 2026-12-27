# Wahj invite site

Retired static files for the old GitHub Pages invite host (no longer published; invites now use `https://wahj.link`). No Firebase, no tracking.

- `.well-known/apple-app-site-association`: lets iOS open `https://wahj.link/i/CODE`
  directly in Wahj (Universal Links). App ID `34W2334MUR.com.Lamis-AlJabli.wahj`, path `/i/*`.
- `404.html`: GitHub Pages serves it for `/i/CODE`. Shown only when Wahj doesn't open the link
  (not installed yet): the code, a copy button, an "Open Wahj" button (`wahj://invite/CODE`)
  and how to join.
- `.nojekyll`: needed so GitHub Pages serves the `.well-known` folder.
- `index.html`, `wahj-icon.png`: a simple home page.

Publish: copy the contents of this folder to the root of a public repository named
`<username>.github.io` and enable GitHub Pages (Settings → Pages → Deploy from branch → main, /root).
The app's `InviteCode.webHost` and the `applinks:` entitlement must match the domain.
