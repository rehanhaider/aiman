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

## One server boundary

When the web app owns its backend, expose a small set of Start server
functions from `src/server/fns.ts`. Keep database drivers and secrets behind
that file or behind modules imported only from it.

```ts
import { createServerFn } from "@tanstack/react-start";
import { z } from "zod";
import { authMiddleware } from "@/server/auth-middleware"; // see Auth below

export const listWidgets = createServerFn({ method: "GET" })
  .middleware([authMiddleware])
  .validator(
    z.object({ q: z.string().optional(), page: z.number().int().min(0) }),
  )
  .handler(({ data, context }) => runtime.widgets.list(context.user, data));
```

When the API is a separate service, call it from the same server functions, not
from the browser. The browser cannot read the JWT cookie, so the server function
takes the JWT from the cookie and sends it to the API. Keep one typed HTTP
boundary in `src/server/api.server.ts`:

```ts
import { ApiError } from "@/lib/api-error"; // see Errors below

export async function apiFetch<T>(
  path: string,
  { jwt, ...init }: RequestInit & { jwt?: string } = {},
): Promise<T> {
  const headers = new Headers(init.headers);
  headers.set("accept", "application/json");
  if (jwt) headers.set("authorization", `Bearer ${jwt}`);
  if (init.body && !headers.has("content-type"))
    headers.set("content-type", "application/json");

  const url = new URL(path, process.env.API_URL);
  const response = await fetch(url, { ...init, headers });
  const text = await response.text();
  const body = text ? JSON.parse(text) : {};
  if (!response.ok) {
    throw new ApiError(
      response.status,
      body.error ?? "request_failed",
      body.message ?? response.statusText,
    );
  }
  return body as T;
}
```

```ts
export const getWidget = createServerFn({ method: "GET" })
  .middleware([authMiddleware])
  .validator(z.object({ id: z.string() }))
  .handler(({ data, context }) =>
    apiFetch<Widget>(`/v1/widgets/${encodeURIComponent(data.id)}`, {
      jwt: context.jwt,
    }),
  );
```

Centralize credentials, error normalization, and 401 handling at this
boundary. Never put login tokens in `localStorage`, and never return the JWT
from a server function.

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

Prewarm route-critical data with `ensureQueryData` in the route loader.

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

Login uses a JWT kept in a cookie. The browser sends the cookie with the first
page request, so the backend can render signed-in pages with their data.

1. The login form calls a `POST` server function. The auth provider checks the
   password and returns a JWT and a refresh token.
2. The server function puts each token in its own cookie: `HttpOnly`,
   `Secure`, `SameSite=Lax`, `Path=/`.
3. The backend stores no session. On every request it verifies the JWT's
   signature, issuer, audience or client ID, and expiry, then checks what the
   user may do.
4. If the JWT has expired, the backend gets a new one with the refresh token
   and replaces the cookie. If that fails, it deletes both cookies and the user
   logs in again.
5. Signing out deletes both cookies and clears the Query cache.

Change data only in `POST` server functions, never in `GET`. `SameSite=Lax`
does not protect `GET` requests that start on another site.

```ts
// src/server/session.server.ts
import { deleteCookie, getCookie, setCookie } from "@tanstack/react-start/server";
import { refreshJwt, verifyJwt, type User } from "@/server/auth-provider.server";

const JWT_COOKIE = "__Host-jwt";
const REFRESH_COOKIE = "__Host-refresh";
const cookie = { httpOnly: true, secure: true, sameSite: "lax", path: "/" } as const;

// Match these to the lifetimes set in the auth provider.
const JWT_SECONDS = 60 * 60;
const REFRESH_SECONDS = 30 * 24 * 60 * 60;

export function startSession(tokens: { jwt: string; refreshToken: string }) {
  setCookie(JWT_COOKIE, tokens.jwt, { ...cookie, maxAge: JWT_SECONDS });
  setCookie(REFRESH_COOKIE, tokens.refreshToken, { ...cookie, maxAge: REFRESH_SECONDS });
}

export function endSession() {
  deleteCookie(JWT_COOKIE, cookie);
  deleteCookie(REFRESH_COOKIE, cookie);
}

// verifyJwt and refreshJwt return null when the token is no longer valid.
export async function currentSession(): Promise<{ user: User; jwt: string } | null> {
  const jwt = getCookie(JWT_COOKIE);
  const user = jwt ? await verifyJwt(jwt) : null;
  if (jwt && user) return { user, jwt };

  const refreshToken = getCookie(REFRESH_COOKIE);
  if (!jwt && !refreshToken) return null;
  const newJwt = refreshToken ? await refreshJwt(refreshToken) : null;
  const refreshedUser = newJwt ? await verifyJwt(newJwt) : null;
  if (!newJwt || !refreshedUser) {
    endSession();
    return null;
  }
  setCookie(JWT_COOKIE, newJwt, { ...cookie, maxAge: JWT_SECONDS });
  return { user: refreshedUser, jwt: newJwt };
}
```

Put this middleware on every server function that reads or changes private
data. The route guard below only controls navigation; it does not protect
data.

```ts
// src/server/auth-middleware.ts
import { createMiddleware } from "@tanstack/react-start";
import { ApiError } from "@/lib/api-error";
import { currentSession } from "@/server/session.server";

export const authMiddleware = createMiddleware({ type: "function" }).server(
  async ({ next }) => {
    const session = await currentSession();
    if (!session) throw new ApiError(401, "unauthorized", "Sign in again.");
    return next({ context: session });
  },
);
```

Define a `whoamiQuery` whose server function returns only the user:
`(await currentSession())?.user ?? null`. Guard the product layout with it, and
keep its pages out of shared caches:

```tsx
export const Route = createFileRoute("/app")({
  headers: () => ({ "Cache-Control": "private, no-store" }),
  beforeLoad: async ({ context, location }) => {
    const user = await context.queryClient.ensureQueryData(whoamiQuery);
    if (!user) throw redirect({ to: "/login", search: { redirect: location.href } });
  },
  component: AppLayout,
});
```

Keep "not signed in" separate from "signed in but not allowed". Redirect the
first to login and render a plain no-access route for the second.

## Errors and feedback

Use typed errors carrying a machine code and human message. When the browser
calls a server function, Start keeps only an error's `message`. Register an
adapter so `status` and `code` arrive too:

```ts
// src/lib/api-error.ts
export class ApiError extends Error {
  constructor(
    public status: number,
    public code: string,
    message: string,
  ) {
    super(message);
  }
}
```

```ts
// src/start.ts
import { createSerializationAdapter } from "@tanstack/react-router";
import { createCsrfMiddleware, createStart } from "@tanstack/react-start";
import { ApiError } from "@/lib/api-error";

const apiErrorAdapter = createSerializationAdapter({
  key: "ApiError",
  test: (value): value is ApiError => value instanceof ApiError,
  toSerializable: ({ status, code, message }) => ({ status, code, message }),
  fromSerializable: ({ status, code, message }) =>
    new ApiError(status, code, message),
});

export const startInstance = createStart(() => ({
  // Start's built-in cross-site check turns off once this file exists.
  requestMiddleware: [
    createCsrfMiddleware({ filter: (ctx) => ctx.handlerType === "serverFn" }),
  ],
  serializationAdapters: [apiErrorAdapter],
}));
```

Show mutation failures through the shadcn Sonner component unless the user must
read the error next to a field.
Use inline error states for failed page queries with a retry action. Never turn
all errors into a generic "Something went wrong" toast.
