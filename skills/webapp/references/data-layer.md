# Data and state ownership

Make ownership obvious from the type of state.

| State                                     | Owner                         |
| ----------------------------------------- | ----------------------------- |
| Remote/server-derived data                | TanStack Query                |
| Shareable filters, sort, pagination, view | TanStack Router search params |
| Cross-route UI preferences and chrome     | Zustand                       |
| Validated multi-field form state          | TanStack Form                 |
| Small transient interaction               | local React state             |

Do not mirror Query data into Zustand. Do not put ordinary form fields in the
global store. Do not use TanStack Store alongside Zustand.

## Server operations

For a new app, put each operation in a server-only module. For example,
`listWidgets(user, filters)` checks membership and reads the permitted rows.
Obtain the user from verified credentials. Never trust a client-supplied
user ID as evidence of identity.

- For a web-only screen, `loadWidgets` can call a TanStack server function.
  Validate the input, resolve the user and call `listWidgets`.
- When mobile needs the same list, add a TanStack server route for
  `GET /v1/widgets`. Share the validation schema and operation. Use that
  endpoint for browser and mobile requests as the feature moves to the API.
  Avoid maintaining duplicate browser endpoints for the same operation.
- During SSR, use the server branch of an isomorphic loader to call the
  authenticated operation in-process. Keep server imports out of the browser
  bundle. For an existing external backend, keep using its API.
- Use safe reads for GET. Return stable JSON errors with an appropriate HTTP
  status. Distinguish missing or invalid authentication (401) from denied
  permission (403).

## Query conventions

Export `queryOptions` so routes and components use the same key and query
function:

```ts
export const widgetKeys = {
  all: ["widget"] as const,
  list: (filters: WidgetFilters) =>
    [...widgetKeys.all, "list", filters] as const,
  detail: (id: string) => [...widgetKeys.all, id] as const,
};

export const widgetListQuery = (filters: WidgetFilters) =>
  queryOptions({
    queryKey: widgetKeys.list(filters),
    queryFn: () => loadWidgets(filters),
    placeholderData: keepPreviousData,
  });
```

Await route-critical data with `ensureQueryData` in the route loader.
Create a QueryClient per SSR request and hydrate the browser from that data.
Set freshness for the feature so hydration avoids redundant requests. Keep
tokens out of serialized state. Fetch detail panels when opened unless the
requested page needs them immediately.

After a mutation, invalidate the narrowest complete prefix. For related
domains, centralize the fan-out in one invalidation graph instead of scattering
extra invalidations across components. Prefer invalidation/refetch over
optimistic cache editing unless latency makes optimism materially better.

Every data surface needs loading, empty, error, and stale/refetch behavior.

## Router search state

Use `validateSearch` with Zod and a safe fallback for every field:

```ts
const searchSchema = z.object({
  q: z.string().optional().catch(undefined),
  status: z.enum(["all", "active", "archived"]).catch("all"),
  sort: z.enum(["updatedAt", "name"]).catch("updatedAt"),
  page: z.number().int().min(0).catch(0),
});
```

Feed the validated search object directly into the Query key. Reset the page
when filters or sort change. This keeps URL, cache, and fetch inputs aligned.

## Zustand

Default to one `src/store/ui.ts`, matching emcp's shape. It may own:

- sidebar pin state;
- command palette visibility;
- theme preference;
- other cross-route interface preferences.

Split a store only when a domain has a distinct lifecycle, persistence rule,
or ownership boundary. Do not create one file per boolean.

For code outside React, use the store's `getState()` directly or expose a
small facade. Keep persisted keys explicit and versioned when the stored shape
may migrate.

## Forms

Use local state for a tiny form with one or two fields and trivial checks.

Use TanStack Form when the form has any of these:

- a Zod schema or field-level validation;
- three or more related fields;
- nested/repeating values;
- dependent fields;
- reusable field components;
- server errors that map back to fields.

The server remains authoritative. Disable duplicate submission, show pending
state inside the action, focus the first invalid field, and keep labels visible.
Use Query mutations for submission and invalidate the correct keys on success.

## Auth

For a new AWS app, use Cognito and verify JWTs with a maintained verifier.
Check signature, issuer, expiry, token use and the expected audience or client
ID for that token type. Preserve existing identity providers and contracts.

### Browser

1. Sign in on the server. Store the Cognito ID JWT and refresh token in
   separate host-only cookies. Set `HttpOnly`, `Secure`, `SameSite=Lax` and
   `Path=/`. Match expiry to each token. Keep credentials out of browser
   JavaScript, localStorage, loader results and logs.
2. Resolve the user from the request cookies before SSR and on protected
   calls. When the ID token expires, refresh through Cognito and verify the
   replacement. Share renewal within one request and save rotated credentials.
   Clear invalid credentials and return the user to sign-in.
3. Protect cookie-authenticated writes against CSRF. Check framework protections
   for server functions and enforce origin or CSRF token checks on custom routes.
4. On sign-out revoke the refresh token, expire both cookies and clear
   user-specific client state, including the Query cache.

### Native clients

When needed, use a public app client in the same user pool. Keep credentials
in OS-protected storage and send an access JWT as `Authorization: Bearer …`.
Validate it for the intended client and required permissions. Reject invalid
bearer credentials without falling back to cookies. Map either verified
identity to the same application user and enforce access in each operation.

### Route guard

A route guard controls navigation. Each protected operation checks access
independently. Here `meQuery` returns the current user or null.

```tsx
export const Route = createFileRoute("/app")({
  headers: () => ({ "Cache-Control": "private, no-store" }),
  beforeLoad: async ({ context, location }) => {
    const user = await context.queryClient.ensureQueryData(meQuery);
    if (!user) throw redirect({ to: "/login", search: { redirect: location.href } });
  },
  component: AppLayout,
});
```

Keep "not signed in" separate from "signed in but not allowed". Redirect the
first to login and render a plain no-access route for the second.

## Errors and feedback

Preserve the status and error code when mapping HTTP errors for the UI.

Show mutation failures through the shadcn Sonner component unless the user must
read the error next to a field.
Use inline error states for failed page queries with a retry action. Never turn
all errors into a generic "Something went wrong" toast.
