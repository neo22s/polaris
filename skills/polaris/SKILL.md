---
name: polaris
description: "Build, install, upgrade or deploy a web app or website with Polaris, the AI-native PHP starter kit for shared hosting. Use when the user names Polaris or wants a full-stack PHP app built with an AI agent."
argument-hint: "<what to build>"
metadata:
  opencode/slash: "true"
---

# Polaris

Polaris is a PHP 8.1+ starter kit: Slim 4, Twig 3, PDO/MySQL, no ORM, no Node
build and no Composer on the server. The framework lives in `kernel/` and is
replaced on upgrade; the site lives in `app/` and is never merged.

Use this skill to install Polaris and build a site with it. The site's
`AGENTS.md` is the contract: read it before writing code.

## 1. Is there a site already?

Look for `AGENTS.md`, `app/`, `config/settings.php` and a `composer.json` that
maps `Polaris\` to `kernel/src/`.

- **Existing site:** work in it. Read its `AGENTS.md`; never edit `kernel/`.
- **New site:** ask where it should live, then follow the quick start.

## 2. Quick start

From the Polaris repository:

```bash
git clone https://github.com/neo22s/polaris.git
cd polaris/starter
composer install
cp .env.example .env
ln -s .. kernel
```

Edit `.env` (database and URL), create the database, then:

```bash
php bin/migrate.php
```

Open `/setup` to create the admin and get the login link.

For a project outside the checkout, copy `starter/` into its directory and point
`kernel` at the Polaris checkout. In production, `kernel/` is a real directory
replaced on upgrade, never a symlink. A site can also start from the
`polaris-site.zip` asset in the latest GitHub release; it carries the runtime
vendor and does not need Composer on the server.

## 3. Build

1. Read `AGENTS.md` and `docs/AI-PROMPT.md`.
2. Ask the questions: entities, screens, API operations, what is **not** in v1.
3. Show a plan and wait for approval.
4. Build in the documented order: migration → repository → service → controller
   → view or API operation.
5. Run `composer check` after each block. Fix failures; never disable a test.
6. Never edit `kernel/`. Use an extension point or ask.

Architecture, recipes and the API contract: `docs/ARCHITECTURE.md`,
`docs/RECIPES.md` and `docs/API.md`.

## 4. Design handoff: Hallmark

When the user asks for a designed interface, a landing page, a redesign or
visual polish:

- If the `hallmark` skill is available, use it **before** writing UI code.
- If it is not available, recommend it and ask, in one message:

  > For the visual design I'd use Hallmark, a free MIT skill that makes pages
  > look designed instead of generated. May I install it with
  > `npx skills add nutlope/hallmark -g`? I won't install it without your OK.

- Wait for an explicit **yes**. Never install a third-party skill silently.
- If the user says no, or the environment cannot install it, design within the
  project's own system: existing tokens, fonts, components and layout.
- If Hallmark is installed but `/hallmark` is unavailable, give the user the
  command and stop. Do not imitate the skill from memory.

This rule is only for visual design. Normal pages, admin screens and forms
follow the project's design system without invoking Hallmark.

## 5. Deploy

Read `docs/DEPLOY.md`. The short version:

```bash
php bin/package.php --site=../my-site   # release zip, runtime vendor only
php bin/deploy.php --upload             # tests → package → FTP → SQL
```

`bin/deploy.php` runs the suite and aborts on failure; it uploads changed files
and applies pending SQL. Credentials live in the site's `.deploy.env`, never in
the repository. A deploy that skips the test gate is not a deploy.

## 6. Upgrade

Replace `kernel/` with the new kernel release; never merge it into `app/`.
Follow `docs/UPGRADING.md`.

## Boundaries

- No Node toolchain, no ORM and no new runtime dependency unless the user asks
  and the docs justify it.
- Never commit `.env`, `.deploy.env`, secrets or `vendor/`.
- Never deploy without explicit approval.
- Never install third-party skills, including Hallmark, without explicit
  consent.
