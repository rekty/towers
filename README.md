# Towers — a building of AI-run companies

[![Made with pollinations.ai](https://raw.githubusercontent.com/pollinations/pollinations/main/packages/ui/src/brand/badge-made-with.svg)](https://pollinations.ai/?ref=badge)

Your own version of **Towers**: a building where every floor is one company, run by one
person and their AI agents. The agents do the daily work (research, outreach, reports) on
**Pollinations**, spend the visitor's own Pollen, and bring decisions that need a human back
to the owner. Visitors rotate a 3D tower, ride between floors, step into any office, browse
the directory and apply to rent the next office.

Live: **https://towers-rekty.pages.dev/**

![Towers](assets/screenshot.png)

Built for [QUEST #17999](https://github.com/pollinations/pollinations/issues/17999).

## Bring your own Pollen

The **Pollinations Connect** button in the top bar runs the OAuth code flow through
[`@pollinations/ui`](https://www.npmjs.com/package/@pollinations/ui) and hands back a scoped
`sk_` key with a 10-point budget and a 7-day expiry. That key stays in `sessionStorage`, and
every agent run sends it straight to `https://gen.pollinations.ai/v1/chat/completions`, so the
run is billed to the visitor, not to the app owner. Without a connected wallet no agent run is
sent at all, and a failed run is reported as a failure instead of being filled with sample text.

Nothing secret ships in the page: the only key in the HTML is the publishable app key
(`pk_…`) the consent screen needs. There is no server function and no owner key — each floor
calls its own published agent (`community/rekty/towers-<company>`) directly, and `agents/`
holds the agent configs plus the script that publishes them.

## What's inside

| Piece | File | Does |
|---|---|---|
| 3D tower | `main.js` | Three.js scene: drag to rotate, scroll to zoom, click a floor, elevator follows your view |
| Companies | `data.js` | 12 floors of businesses + the one vacant office |
| Game state | `state.js` | Wallet balance, revenue/reputation, agent log, decision queue (localStorage) |
| Wallet | `byop.js` | Reads the connect widget's key, fetches the live Pollen balance |
| Agent client | `api.js` | Calls `community/rekty/towers-<company>` with the visitor's key; failures surface as failures |
| Agents | `agents/` | One prompt agent per company, plus `publish.sh` to create them |
| Local server | `server.mjs` | Zero-dependency static dev server; the page calls Pollinations itself |

## Run locally

```bash
cd towers
node server.mjs
# → http://127.0.0.1:4173
```

Agent runs need a Pollen wallet: click **Pollinations Connect**. The app holds no key of its
own, so nothing local can stand in for it. The eleven agents have to be published once (see
[`agents/README.md`](agents/README.md)) before a run can succeed.

The dev server reads no `.env`, and nothing here needs an owner key. **Never commit an `sk_` key
or paste one into browser code.**

## How the loop plays

1. Connect a Pollen wallet — agent runs are paid from it, and no run starts without one.
2. Open a floor, press **Run the workday** — each agent spends its cost, calls Pollinations,
   and its report lands in the activity feed with a revenue delta.
3. ~30% of runs surface a **decision** (Approve / Revise / Hold) — the human part of the job.
   Approving pays reputation and revenue.
4. **Advance to next day** in the wallet; revenue drifts daily.
5. Floor 1 is vacant: submit a rental application (0.5 Pollen) to claim it.

## Deploy

```bash
sh deploy.sh
```

The live site is **https://towers-rekty.pages.dev/**, served by the Pages project
`towers-rekty` in the account that owns it. `towers.pages.dev` belongs to an unrelated
project, and `towers-ei1.pages.dev` was deployed from a different Cloudflare account, so
the Pages project name is not the same string as the live host. `deploy.sh` looks up the
project that serves the live host and deploys into it; it refuses to guess a name, because
deploying a wrong one silently creates a second, empty project.

Wrangler must therefore be logged in to the Cloudflare account that owns that project:

```bash
sh deploy.sh --list   # lists Project Name + Domain for the current credentials
```

If `towers-rekty.pages.dev` is not in that list, the site lives in another account — log in
to it (`npx wrangler logout && npx wrangler login`) or pass credentials from it for one run:

```bash
CLOUDFLARE_API_TOKEN=... CLOUDFLARE_ACCOUNT_ID=... sh deploy.sh
```

`PAGES_PROJECT` skips the lookup when you already know the project name, and `PAGES_HOST`
deploys a different site. `PAGES_ORIGIN` overrides the origin the build marker is read
back from (for example a preview host).

`deploy.sh` copies the folder to a staging directory without `.env`, `.git` or
`.wrangler` and deploys that. Do not deploy `.` directly: Pages uploads every file
and ignores `.gitignore`, so a leftover `.env` becomes a public `/.env`.

There is no `functions/` directory: the page calls the agent models directly, so a deploy
only uploads the static files and `assets/`. The script uses `--branch main`, otherwise the
upload lands as a preview deployment instead of production. The app key's redirect URI must
be the deployed origin (`https://towers-rekty.pages.dev/`).

Each run writes a unique build id into `/build.txt` inside the upload, then reads that file
back from the live host and compares it. A plain `HTTP 200` proves nothing here — the host
was answering 200 before the deploy — while a matching marker proves the upload being served
is the one just made. A mismatch is retried for about 15 seconds (propagation), then the
script fails with the expected and actual values instead of reporting success.

## License

MIT — see [LICENSE](LICENSE).
