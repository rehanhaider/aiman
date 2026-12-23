import server from "./server.js";

/**
 * Converts between API Gateway HTTP API events (payload format 2.0) and the
 * Web Fetch Request and Response that the TanStack Start server build uses.
 *
 * CloudFront forwards the viewer's host as `x-forwarded-host`, because API
 * Gateway sees its own host. The adapter rebuilds the public URL from it, so
 * absolute URLs the app renders point at the CloudFront address.
 */

/** Content types returned as UTF-8 text. Everything else is returned base64. */
const TEXTUAL_CONTENT_TYPE =
  /^(?:text\/|application\/(?:json|xml|javascript|x-ndjson|rss\+xml|atom\+xml)|image\/svg\+xml)/i;

function requestUrl(event) {
  const headers = event.headers ?? {};
  const host =
    headers["x-forwarded-host"] ?? headers.host ?? event.requestContext?.domainName ?? "localhost";
  const query = event.rawQueryString ? `?${event.rawQueryString}` : "";
  return `https://${host}${event.rawPath ?? "/"}${query}`;
}

export function toFetchRequest(event) {
  const method = event.requestContext?.http?.method ?? "GET";
  const headers = new Headers();

  for (const [name, value] of Object.entries(event.headers ?? {})) {
    // The URL is the source of truth for the host.
    if (value !== undefined && name.toLowerCase() !== "host") headers.set(name, value);
  }
  if (event.cookies?.length) headers.set("cookie", event.cookies.join("; "));

  const hasBody = event.body !== undefined && event.body !== null && method !== "GET" && method !== "HEAD";

  return new Request(requestUrl(event), {
    method,
    headers,
    ...(hasBody
      ? { body: event.isBase64Encoded ? Buffer.from(event.body, "base64") : event.body }
      : {}),
  });
}

export async function toLambdaResult(response) {
  // Set-Cookie stays split. Joining several cookies with commas breaks them.
  const cookies =
    typeof response.headers.getSetCookie === "function" ? response.headers.getSetCookie() : [];
  const headers = {};
  response.headers.forEach((value, name) => {
    if (name.toLowerCase() !== "set-cookie") headers[name] = value;
  });

  const body = Buffer.from(await response.arrayBuffer());
  const isTextual = TEXTUAL_CONTENT_TYPE.test(response.headers.get("content-type") ?? "");

  return {
    statusCode: response.status,
    headers,
    ...(cookies.length > 0 ? { cookies } : {}),
    body: isTextual ? body.toString("utf8") : body.toString("base64"),
    isBase64Encoded: !isTextual,
  };
}

export async function handler(event) {
  try {
    return await toLambdaResult(await server.fetch(toFetchRequest(event)));
  } catch (error) {
    console.error("Request failed", error);
    return {
      statusCode: 500,
      headers: { "content-type": "text/plain; charset=utf-8", "cache-control": "no-store" },
      body: "Temporarily unavailable. Please try again.",
      isBase64Encoded: false,
    };
  }
}
