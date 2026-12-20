---
name: webapp
description: "Build or redesign production web applications, SaaS products, dashboards, admin consoles, internal tools, and their public marketing pages using the Mizanic/emcp house system: TanStack Start + file-based Router + Query, TanStack Table/Form when the problem needs them, Zustand for client UI state, Tailwind CSS v4, and official shadcn/ui components configured with the Base UI option. Use for new web apps, app scaffolds, product shells, CRUD/table/form work, public-plus-authenticated products, or when an existing result feels cramped, generic, inconsistently spaced, or visually below the reference quality. Not for React Native or an existing non-TanStack frontend unless the user asks to migrate it."
---

# Web application house system

Build one coherent product with two deliberately different surfaces:

- **Public surface:** Mizanic/emcp marketing rhythm — wide containers, strong
  typography, 40–48px CTAs, generous sections, real visual hierarchy.
- **Product surface:** emcp application rhythm — compact controls and tables,
  restrained type, persistent shell, dense but never cramped.

Do not apply product density to a landing page. Do not apply landing-page
scale to an admin table.

## Start with the live project

For an existing codebase:

1. Read the nearest `AGENTS.md`, manifests, routes, styles, shared UI, state,
   and tests before proposing changes.
2. Identify whether each route is public, product, or mixed.
3. Audit the current page at desktop and mobile widths when browser tooling is
   available. Record control height, container width, side padding, section
   padding, heading scale, and repeated component variants.
4. Preserve working behavior. Reuse the current component system when it
   already matches this skill; do not create a parallel design system.

For a new project, read `references/scaffold.md` and
`references/design-system.md` before writing files.

## Fixed foundation

| Concern         | Default                                                                       |
| --------------- | ----------------------------------------------------------------------------- |
| Framework       | TanStack Start on Vite, React 19, strict TypeScript                           |
| Routing         | File-based TanStack Router                                                    |
| Server data     | TanStack Query                                                                |
| Tables          | TanStack Table when sorting, selection, pagination, or reusable columns exist |
| Forms           | TanStack Form for validated or multi-field forms; local state for tiny forms  |
| Client UI state | One focused Zustand store by default                                          |
| Styling         | Tailwind CSS v4 with CSS-first semantic tokens                                |
| Components      | Official shadcn/ui registry components, configured with `--base base`         |
| Icons           | Lucide React unless the project already has a deliberate icon system          |
| Fonts           | Bundled Geist Variable + Geist Mono Variable packages                         |
| Validation      | Zod at external boundaries, URL search params, and form schemas               |

Prefer the TanStack solution when it owns the problem. Do not use TanStack
Store in addition to Zustand. Do not add Table, Form, or Virtual merely to
decorate the dependency list.

The user has approved every package listed under "Dependencies" in
`references/scaffold.md`. Add the ones the work needs without asking, and name
them in your report. Ask before adding any other package.

## Architecture

The API is the backend. The website and any mobile app call the same API.

| Part         | What it does                                                             | When serverless      |
| ------------ | ------------------------------------------------------------------------ | -------------------- |
| Web app      | TanStack Start. Builds the pages. No backend logic and no database access | Its own Lambda       |
| API          | All backend logic, under `/v1`. The only part that reaches the database  | Its own Lambda       |
| Static files | JavaScript, CSS, fonts, and images                                       | S3 behind CloudFront |

- The browser calls `/v1` directly. The web app also calls `/v1` when it builds
  a page.
- A server function may only wrap a call to the API. Use one when the browser
  cannot make the call itself, as with the login cookies. Never put backend
  logic or database access in a server function.
- If the project already has an API, keep it. Do not move or rewrite it.
- The API can be in any language. If there is no API yet and the user has not
  chosen a stack for it, ask.

**Hosting.** If the project is serverless, use the config in
`references/serverless.md`. If it is not, ask the user where it should run. If
you cannot tell, ask.

**Deviations.** A project that cannot follow these rules may deviate. Before you
implement anything, tell the user which rule does not fit, why, and what you
would do instead. Then wait for their answer. If an existing project already
differs, report it and leave it as it is unless the user asks you to change it.

## Non-negotiable rules

1. Keep server data in Query, shareable list state in Router search params,
   app-wide UI preferences in Zustand, and short-lived interaction state
   locally.
2. Follow the Architecture section: the web app has no backend of its own. Keep
   secrets and login tokens in `*.server.ts` files, which never reach the
   browser.
3. Use TanStack Start for public pages too. Choose how each route renders
   from the table in "Rendering per route".
4. Use semantic component tokens (`bg-background`, `text-muted-foreground`,
   `border-border`, `bg-primary`). Keep status colors behind literal semantic
   maps so Tailwind can detect them.
5. Use `data-theme` before first paint. Ship light and dark tokens; do not
   simulate a second theme with filters.
6. Treat `components/ui` as shared library code. Put product composites and
   marketing composites outside it.
7. Log users in with a JWT kept in an HttpOnly cookie, never in
   `localStorage`. The backend stores no session. Read the Auth section of
   `references/data-layer.md`.

## Rendering per route

| Route                                   | Rendering                              |
| --------------------------------------- | -------------------------------------- |
| Signed-in                               | Server-render; never in a shared cache |
| Public, content changes between deploys | Server-render                          |
| Public, content changes only on deploy  | `prerender`                            |

Do not use SPA mode, and do not set `ssr: false` on the root route, unless the
user asks for it. Login tokens in `localStorage` are not a reason to render in
the browser: move the login to cookies first (rule 7). When you review an
existing app, report SPA mode as a gap, not as a match.

## shadcn boundary

Use shadcn/ui, not an imitation of its conventions:

1. Initialize shadcn through its official CLI with the Base UI option.
2. Add primitives and blocks with `shadcn add`; let the project
   `components.json` select the correct Base UI-backed registry variant.
3. Import UI in routes, features, and composites only from
   `@/components/ui/*`. Never import `@base-ui/react` from application code.
4. Direct Base UI imports may appear inside source generated by shadcn because
   Base UI is the selected internal primitive layer. Do not hand-author a
   replacement wrapper when a shadcn component exists.
5. If the registry lacks a needed component, first compose installed shadcn
   components. Ask before introducing a direct Base UI primitive as a custom
   exception.

Read `references/scaffold.md` for the exact CLI workflow and
`references/components.md` before installing or modifying components.

Read `references/data-layer.md` whenever data, auth, mutations, caching, or
state ownership is involved.

## Visual contract

### Product UI

- Default desktop control: 32px (`h-8`); prominent app action: 36px
  (`h-9`). Keep coarse-pointer/mobile targets at least 44px.
- App shell: 48px top bar, `px-6 py-5` page frame on desktop, smaller padding
  on narrow screens.
- Page title: `text-xl font-semibold`; body: `text-sm`; metadata: `text-xs`.
- Cards and table shells use borders and quiet surface steps. Reserve strong
  shadows for overlays.

### Public UI

- Hero CTA: never reuse the compact app `lg` size. Use 40px for secondary
  public actions and 48px for the primary hero CTA.
- Container: `max-w-6xl` for text-led SaaS pages; `max-w-7xl` for image-led or
  editorial layouts. Do not default a full landing page to `max-w-5xl`.
- Side padding: `px-5 sm:px-6 lg:px-8`.
- Section rhythm: normally 80–96px vertically (`py-20 md:py-24`).
- Hero title: roughly `text-4xl` to `text-6xl/7xl`; section title:
  `text-3xl` to `text-5xl`, chosen by content and hierarchy.
- Use fewer, stronger sections. Avoid a stack of interchangeable icon cards.

Read `references/marketing.md` for public routes and
`references/app-shell.md` for authenticated routes. Read
`references/components.md` before changing primitives or repeated
composites.

## Starter assets

Copy only what the project needs:

```text
assets/styles.css                  -> merge house tokens/utilities into the shadcn CSS file
assets/lib/{utils,colors}.ts       -> src/lib/
assets/store/ui.ts                 -> src/store/ui.ts
assets/hooks/use-mobile.ts         -> src/hooks/
assets/components/ui.tsx           -> src/components/ui-composites.tsx
assets/components/marketing.tsx    -> src/components/marketing/layout.tsx
assets/serverless/*                -> see references/serverless.md
```

Create `src/components/ui/*` with the shadcn CLI; do not copy a hand-built
primitive set. Preserve imports and base layers written by `shadcn init` when
merging the house stylesheet. Rename storage keys and brand tokens immediately.
The remaining assets are a baseline, not permission to paste every composite
into every project.

## Build sequence

1. Write a route and surface map: public, auth, and product routes.
2. Scaffold the emcp-shaped folder and dependency layout.
3. Establish brand tokens and both theme values before page-level styling.
4. Install the required shadcn components, then apply the house size ladder.
5. Build public shell and app shell separately; share tokens, not density.
6. Wire Query/Router/Zustand ownership before complex pages.
7. Build real states: loading, empty, error, disabled, pending, destructive,
   mobile, and keyboard.
8. Validate the entire flow, not isolated screenshots.

## Quality gate

Before completion:

- Run typecheck, tests, and production build.
- Compare desktop and mobile screenshots against the requested reference
  language.
- Check light and dark reloads for theme flash.
- Request a signed-in page with a valid login cookie. The HTML must contain
  the page's data, not an empty shell.
- Verify public CTAs are 40–48px and app controls follow the product scale.
- Check container width, side padding, and section gaps at common breakpoints.
- Verify keyboard focus, Escape behavior, labels, empty/loading/error states,
  and reduced motion.
- Search for duplicate primitives, raw palette classes, server data in
  Zustand, and accidental one-off spacing.
- Search application code outside `components/ui` for direct
  `@base-ui/react` imports; the result must be empty.

## References

| File                          | Read when                                               |
| ----------------------------- | ------------------------------------------------------- |
| `references/scaffold.md`      | creating or restructuring a project                     |
| `references/design-system.md` | tokens, spacing, type, themes, or visual judgment       |
| `references/marketing.md`     | landing pages and other public routes                   |
| `references/app-shell.md`     | authenticated shell, navigation, command palette        |
| `references/components.md`    | primitives and reusable composites                      |
| `references/data-layer.md`    | API calls, Query, Router state, Zustand, login          |
| `references/serverless.md`    | the project runs on AWS Lambda, or will                 |
| `references/pages.md`         | product list, detail, table, dashboard, and form routes |
