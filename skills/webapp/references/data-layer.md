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

## The API

The API is the backend, under `/v1`. The website and any mobile app use the same
endpoints. The web app never reaches the database.

Every API follows this contract, in any language:

- It takes the JWT from the `Authorization: Bearer` header. If there is none, it
  takes it from the `__Host-jwt` cookie. Mobile apps and the web app's server
  code send the header; the browser sends the cookie.
- On every request it verifies the JWT's signature, issuer, audience or client
  ID, and expiry, then checks what the user may do. It stores no session.
- Errors are JSON, `{ error, message }`, with the right status. An expired or
  missing JWT is `401`.
- It never changes data in a `GET`. `SameSite=Lax` cookies do not protect `GET`
  requests that start on another site.

| Endpoint           | Takes               | Returns                                      |
| ------------------ | ------------------- | -------------------------------------------- |
| `POST /v1/login`   | email and password  | `{ jwt, refreshToken }`                      |
| `POST /v1/refresh` | `{ refreshToken }`  | `{ jwt }`, and a new `refreshToken` if it changed |
| `GET /v1/me`       | the JWT             | the signed-in user, or `401`                 |

If an existing API does not meet this contract, tell the user before you work
around it or change it.

Call the API only through `src/lib/api.ts`. The browser calls `/v1` directly.
While a page is being built, the web app calls the same endpoint from the server:

```ts
// src/lib/api.ts
import { createIsomorphicFn } from "@tanstack/react-start";
import { callApi } from "@/server/call-api.server";
import { renewLogin } from "@/server/login";

export class ApiError extends Error {
  constructor(
    public status: number,
    public code: string,
    message: string,
  ) {
    super(message);
  }
}

// Several calls can fail at once when the JWT expires. Renew it only once.
let renewal: Promise<boolean> | null = null;
const renewOnce = () =>
  (renewal ??= renewLogin().finally(() => {
    renewal = null;
  }));

const send = createIsomorphicFn()
  .client(async (path: string, init: RequestInit) => {
    const response = await fetch(path, init);
    if (response.status !== 401 || !(await renewOnce())) return response;
    return fetch(path, init);
  })
  .server((path: string, init: RequestInit) => callApi(path, init));

export async function apiFetch<T>(
  path: string,
  init: RequestInit = {},
): Promise<T> {
  const headers = new Headers(init.headers);
  headers.set("accept", "application/json");
  if (init.body && !headers.has("content-type"))
    headers.set("content-type", "application/json");

  const response = await send(path, { ...init, headers });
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
// src/server/call-api.server.ts
import { currentJwt, renewSession } from "@/server/session.server";

export async function callApi(path: string, init: RequestInit) {
  const request = (jwt: string | null) => {
    const headers = new Headers(init.headers);
    if (jwt) headers.set("authorization", `Bearer ${jwt}`);
    return fetch(`${process.env.API_URL}${path}`, { ...init, headers });
  };
  const response = await request(await currentJwt());
  if (response.status !== 401) return response;
  const jwt = await renewSession();
  return jwt ? request(jwt) : response;
}
```

`API_URL` is the API's address without `/v1`. It is a server setting, so never
give it a `VITE_` prefix.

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

The website keeps the JWT in a cookie that page code cannot read. The browser
sends it with the first page request, so signed-in pages arrive with their data.
A mobile app calls the same `/v1/login` and keeps the tokens in its own secure
storage.

1. The login form calls `signIn`, a server function that wraps `/v1/login`.
2. `signIn` puts each token in its own cookie: `HttpOnly`, `Secure`,
   `SameSite=Lax`, `Path=/`. Never put login tokens in `localStorage`, and never
   return one to the browser.
3. When the API answers `401`, the web app renews the JWT once through
   `/v1/refresh` and repeats the call. If that fails, it deletes both cookies and
   the user logs in again.
4. `signOut` deletes both cookies. Clear the Query cache after it.

```ts
// src/server/session.server.ts
import {
  deleteCookie,
  getCookie,
  getRequest,
  setCookie,
} from "@tanstack/react-start/server";

export type Tokens = { jwt: string; refreshToken?: string };

const JWT_COOKIE = "__Host-jwt";
const REFRESH_COOKIE = "__Host-refresh";
const cookie = { httpOnly: true, secure: true, sameSite: "lax", path: "/" } as const;

// Match these to the lifetimes the API gives its tokens.
const JWT_SECONDS = 60 * 60;
const REFRESH_SECONDS = 30 * 24 * 60 * 60;

export function startSession(tokens: Tokens) {
  setCookie(JWT_COOKIE, tokens.jwt, { ...cookie, maxAge: JWT_SECONDS });
  if (tokens.refreshToken)
    setCookie(REFRESH_COOKIE, tokens.refreshToken, { ...cookie, maxAge: REFRESH_SECONDS });
}

export function endSession() {
  deleteCookie(JWT_COOKIE, cookie);
  deleteCookie(REFRESH_COOKIE, cookie);
}

// One page can make several API calls. They share one renewal.
const renewals = new WeakMap<Request, Promise<string | null>>();

export function renewSession(): Promise<string | null> {
  const page = getRequest();
  const renewal = renewals.get(page) ?? renew();
  renewals.set(page, renewal);
  return renewal;
}

async function renew(): Promise<string | null> {
  const refreshToken = getCookie(REFRESH_COOKIE);
  if (!refreshToken) return null;
  const response = await fetch(`${process.env.API_URL}/v1/refresh`, {
    method: "POST",
    headers: { "content-type": "application/json" },
    body: JSON.stringify({ refreshToken }),
  });
  if (response.status >= 500) throw new Error("The login could not be renewed.");
  if (!response.ok) {
    endSession();
    return null;
  }
  const tokens = (await response.json()) as Tokens;
  startSession(tokens);
  return tokens.jwt;
}

export async function currentJwt(): Promise<string | null> {
  return (await renewals.get(getRequest())) ?? getCookie(JWT_COOKIE) ?? null;
}
```

```ts
// src/server/login.ts
import { createServerFn } from "@tanstack/react-start";
import { z } from "zod";
import { endSession, renewSession, startSession } from "@/server/session.server";

export const signIn = createServerFn({ method: "POST" })
  .validator(z.object({ email: z.string(), password: z.string() }))
  .handler(async ({ data }) => {
    const response = await fetch(`${process.env.API_URL}/v1/login`, {
      method: "POST",
      headers: { "content-type": "application/json" },
      body: JSON.stringify(data),
    });
    const body = await response.json();
    if (!response.ok) return { ok: false, message: String(body.message) };
    startSession(body);
    return { ok: true, message: "" };
  });

export const signOut = createServerFn({ method: "POST" }).handler(() => {
  endSession();
});

export const renewLogin = createServerFn({ method: "POST" }).handler(
  async () => (await renewSession()) !== null,
);
```

```ts
// src/queries/me.ts
import { queryOptions } from "@tanstack/react-query";
import { ApiError, apiFetch } from "@/lib/api";

export type User = { id: string };

export const meQuery = queryOptions({
  queryKey: ["me"],
  queryFn: () =>
    apiFetch<User>("/v1/me").catch((error: unknown) => {
      if (error instanceof ApiError && error.status === 401) return null;
      throw error;
    }),
});
```

Guard the product layout with `meQuery`, and keep its pages out of shared caches.
The guard only controls navigation. The API protects the data:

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

`apiFetch` turns every API error into an `ApiError` with its status and code.

Show mutation failures through the shadcn Sonner component unless the user must
read the error next to a field.
Use inline error states for failed page queries with a retry action. Never turn
all errors into a generic "Something went wrong" toast.
