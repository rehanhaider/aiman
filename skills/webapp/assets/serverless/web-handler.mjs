// The web app on Lambda. Turns a REST API Gateway request into the Request that
// TanStack Start's server build takes, and its Response into an answer.
// Package this file as handler.mjs, next to server.js.
import server from "./server.js";

export function toRequest(event) {
  const headers = new Headers();
  for (const [name, values] of Object.entries(event.multiValueHeaders ?? {}))
    for (const value of values) headers.append(name, value);
  headers.delete("host");

  // API Gateway sees its own host. CloudFront passes on the visitor's.
  const host = headers.get("x-forwarded-host") ?? event.requestContext.domainName;
  const url = new URL(`https://${host}${event.path}`);
  for (const [name, values] of Object.entries(event.multiValueQueryStringParameters ?? {}))
    for (const value of values) url.searchParams.append(name, value);

  const method = event.httpMethod;
  const hasBody = event.body && method !== "GET" && method !== "HEAD";
  const body = hasBody
    ? Buffer.from(event.body, event.isBase64Encoded ? "base64" : "utf8")
    : undefined;
  return new Request(url, { method, headers, body });
}

export async function toResult(response) {
  const multiValueHeaders = {};
  for (const [name, value] of response.headers) (multiValueHeaders[name] ??= []).push(value);
  return {
    statusCode: response.status,
    multiValueHeaders,
    body: await response.text(),
    isBase64Encoded: false,
  };
}

export async function handler(event) {
  try {
    return await toResult(await server.fetch(toRequest(event)));
  } catch (error) {
    console.error("The page could not be built", error);
    return {
      statusCode: 500,
      headers: { "content-type": "text/plain; charset=utf-8", "cache-control": "no-store" },
      body: "Temporarily unavailable. Please try again.",
      isBase64Encoded: false,
    };
  }
}
