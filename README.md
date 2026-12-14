# Polaris

**Build a real web app with AI — on standard shared hosting.**

**Website and docs:** [neo22s.github.io/polaris-web](https://neo22s.github.io/polaris-web/)

Describe it. The AI builds it. Polaris keeps it secure, fast and easy to update.

**Up to 4× faster than Laravel** and in the same league as Symfony, with a
fraction of the moving parts. It runs on any standard shared host: PHP 8.1+,
MySQL and FTP. No SSH, Docker, Node or Composer on the server.

[Start with a prompt](#start-with-a-prompt) · [What you get](#what-you-get) ·
[Performance](#performance) · [For developers](#for-developers)

---

## An app you own

Most AI website builders keep your site inside their platform. Polaris gives you
a normal PHP app on your own shared hosting: your code, your domain, your data.
No subscription, no lock-in. It is not only for websites: dashboards, client
portals, internal tools and SaaS fit the same base.

It is a starter kit. The boring parts are already solved — login, security,
forms, uploads, translations, API, deployment — and an AI agent builds your
product on top.

## Who is it for?

- **People with an idea, not necessarily programmers.** If you can describe the
  app and answer an agent's questions, you can build it. You do not need to
  write PHP: the agent follows the same standards a senior team would use, so you
  get clean, tested, documented code.
- **Developers** who want a small, secure base without merging a framework on
  every upgrade.
- **Small projects** that should run on a €5 shared hosting plan, without Docker,
  Node or a server administrator.

You need three things: a hosting account with PHP 8.1+ and MySQL, a domain
(optional to start), and an AI agent that can read files — OpenCode, Claude Code,
Cursor or similar.

## What you get

| | |
|---|---|
| **Your site, your hosting** | A normal PHP application. Export it, move it, keep it. |
| **Secure by default** | Magic-link login, CSRF on forms, prepared SQL, validated uploads, security headers. |
| **Easy updates** | The framework lives in `kernel/` and is replaced on upgrade; your code in `app/` is never merged. |
| **AI-ready** | `AGENTS.md` is the contract the agent follows; `composer check` runs the tests before anything ships. |
| **Professional by default** | Clean code, DRY, typed PHP 8.1+, PSR-12, 200 tests, PHPStan level 6, docs and conventions. |
| **Fast** | Up to 4× faster than Laravel and in the same league as Symfony ([benchmark](#performance)). |
| **Cheap to run** | PHP + MySQL, file cache, no Redis, no Node, no Docker. |
| **No lock-in** | MIT licensed. The code is yours. |

## How it works

1. Put the repository on your machine — or ask your agent to do it.
2. Paste the prompt below into your AI agent.
3. Answer its questions. It shows you a plan first, then builds, tests and tells
   you how to deploy.

The agent writes the code; you approve the plan. The tests and the conventions in
`AGENTS.md` are what keep it honest when the agent gets something wrong.

## Install as a skill

If your agent supports skills (Claude Code, Codex, OpenCode), install Polaris as
a skill instead of pasting the prompt:

```bash
npx skills add neo22s/polaris -g
```

Then tell the agent what to build. The skill covers the install, the `AGENTS.md`
contract, `composer check` and the deploy. If you ask for a designed interface,
it recommends Hallmark and asks before installing it.

Source: [`skills/polaris/SKILL.md`](skills/polaris/SKILL.md).

## Start with a prompt

Paste this into OpenCode, Claude Code, Cursor or any agent that can read your
files:

```text
Install Polaris (https://github.com/neo22s/polaris) and build me a web app.

Read AGENTS.md first: it is the contract you must follow here. Then read
docs/AI-PROMPT.md and follow it exactly:

- ask me the questions it lists, and wait for the answers before writing code;
- show me a plan (entities, screens, API operations, and what you will NOT
  build in v1) and wait for my approval;
- build in its order, run `composer check` after each block, and fix failures
  instead of disabling tests;
- never edit kernel/. Use an extension point or ask me.

When you are done, tell me what you built, what is missing, and how to deploy.
```

No domain yet? `starter/` is a complete site you can run locally:

```bash
cd starter && composer install && cp .env.example .env
ln -s .. kernel && php bin/migrate.php && php -S 127.0.0.1:8000 -t .
```

Open `/setup`, create the admin, use the printed login link.

## What the AI can build

- Public pages, a blog or a small CMS.
- Accounts with passwordless login and an admin area.
- Forms, contact messages and newsletters.
- File and image uploads, re-encoded for safety.
- A REST API and an MCP server from the same operation definitions.
- Multilingual sites with URL-prefixed locales.
- A deploy script that uploads only what changed.

## Performance

**Up to 4× faster than Laravel** on the same hardware, and in the same league as
Symfony. On a JSON route Polaris is about 2× Laravel; on a rendered page with a
database query, up to ~4×.

We benchmarked Polaris against Laravel, Symfony, bare Slim and raw PHP with the
same PHP-FPM, MySQL and data. The full numbers, the hardware and the caveats are
in [`bench/RESULTS.md`](bench/RESULTS.md); reproduce them with
[`bench/README.md`](bench/README.md).

Bare Slim is faster because it has no auth, sessions, i18n, CSRF or security
headers. Polaris pays for those on every request; that is the trade for a
full-stack kit.

## For developers

**Stack.** PHP 8.1+, Slim 4, Twig 3, PDO/MySQL. No ORM, no Node build, no
Composer on the server.

**Structure.**

```
kernel/   framework: read-only, replaced on upgrade
app/      your product
```

One `composer.json`, two namespaces, no class shadowing. Extension points are
documented in [`docs/ARCHITECTURE.md`](docs/ARCHITECTURE.md). The repository also
ships `skills/polaris/SKILL.md`; install it with
`npx skills add neo22s/polaris -g`.

**Commands.**

```bash
composer check                  # lint + PHPStan + PHPUnit (the gate)
php bin/make.php crud Product   # repository, API, admin, views, migration
php bin/package.php --site=...  # release zip without dev dependencies
php bin/deploy.php --upload     # test gate → package → FTP → pending SQL
```

**Requirements.** A standard shared host with PHP 8.1+ (`pdo_mysql`, `mbstring`,
`json`; `gd` and `intl` recommended), MySQL 5.7+/MariaDB 10.2+ and FTP. Apache
or LiteSpeed use the bundled `.htaccess`; nginx has a snippet in the docs. No
SSH, Docker, Node or Composer on the server.

**Testing.** 200 tests; `composer check` is the only gate. 189 run with no
services, 11 need MySQL and skip when it is absent. CI sets
`POLARIS_REQUIRE_INTEGRATION=1` so a missing database cannot look like a pass.

**Security.** Magic links hashed at rest and single use; CSRF on state-changing
requests; prepared statements with typed binds; uploads validated and re-encoded;
safe redirects; no traces in production. Details in [`SECURITY.md`](SECURITY.md).

**Versioning.** SemVer. In `0.x` anything may break; 1.0 means no breaking
changes. `CHANGELOG.md` must have an entry for the version.

**Docs.** [AI prompt](docs/AI-PROMPT.md) · [Architecture](docs/ARCHITECTURE.md) ·
[Conventions](docs/CONVENTIONS.md) · [API/MCP](docs/API.md) ·
[Install](docs/INSTALL.md) · [Deploy](docs/DEPLOY.md) ·
[Testing](docs/TESTING.md) · [Recipes](docs/RECIPES.md) ·
[Adding a language](docs/ADDING-A-LANGUAGE.md) · [Upgrading](docs/UPGRADING.md) ·
[Roadmap](docs/ROADMAP.md) · [Benchmark](bench/README.md) ·
[Agent skill](skills/polaris/SKILL.md).

## License

MIT — see [`LICENSE`](LICENSE). The name and logo are not covered by the license;
see [`TRADEMARK.md`](TRADEMARK.md).

Polaris is **not affiliated** with `polaris/core` (by 2am.tech), which declares
the same `Polaris\` PHP namespace. Do not install both in one project: Composer
cannot map `Polaris\` to two directories.
