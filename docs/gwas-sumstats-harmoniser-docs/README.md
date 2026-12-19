# Documentation website

The [GWAS summary statistics harmoniser documentation](https://gwas-catalog.github.io/sumstats-harmoniser/) is built with Docusaurus.

## Work locally

Install Node.js 20 to match the deployment workflow. Run these commands from this directory:

```bash
npm ci
npm start
```

Open `http://localhost:3000/sumstats-harmoniser/` to preview the site. Edit documentation in `docs/` and blog posts in `blog/`. Site settings, including navigation and deployment URLs, are in `docusaurus.config.ts`.

Before publishing, build the site and check TypeScript:

```bash
npm run build
npm run typecheck
```

The build writes the website to `build/`. To preview that build, run `npm run serve`.

## GitHub Pages deployment

The `Deploy Documentation` workflow runs on pushes to `main` and `dev`. It builds the site and uses `peaceiris/actions-gh-pages` to publish the generated files to the `gh-pages` branch.

In the repository's **Settings → Pages**, select **Deploy from a branch**, then choose **gh-pages** and **/ (root)**. The published site is served at:

https://gwas-catalog.github.io/sumstats-harmoniser/

Keep the deployment settings in `docusaurus.config.ts` aligned with this address:

- `url`: `https://gwas-catalog.github.io`
- `baseUrl`: `/sumstats-harmoniser/`
- `organizationName`: `gwas-catalog`
- `projectName`: `sumstats-harmoniser`
