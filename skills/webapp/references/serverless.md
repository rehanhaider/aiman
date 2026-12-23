# Serverless on AWS

For new AWS projects, deploy the entire TanStack Start server build together.
Keep existing deployment boundaries unless the user authorizes a migration.

```text
Browser ─► CloudFront ─┬─► private S3 for static assets
                       └─► API Gateway HTTP API ─► one application Lambda
Native clients use the same CloudFront address for shared /v1 routes.
```

The default route forwards payload format 2.0 to the handler. TanStack Start
routes pages, server functions and any HTTP endpoints. SSR invokes local
server operations directly. The handler buffers the response before delivery.

## Files

| Copy                                | To                                               |
| ----------------------------------- | ------------------------------------------------ |
| `assets/serverless/main.tf`         | the project's Terraform folder                   |
| `assets/serverless/web-handler.mjs` | the web app, packaged as `handler.mjs`           |

Keep the project's own Terraform state, provider, and tags. If the project uses
another tool, such as CDK, build the same resources with it. Do not add
Terraform beside it.

Set `name` and `web_zip` for the application. Pass server settings through
`environment` and scope `policy_json` to required resources. The template
covers hosting. Configure identity and database resources per project.

List every file in the web app's `public/` folder in `static_paths`. A path that
is missing there goes to the application Lambda.

## Package the web app

```bash
pnpm build
rm -rf build && mkdir -p build/web
cp -R dist/server/. build/web/
cp web-handler.mjs build/web/handler.mjs
printf '{ "type": "module" }\n' > build/web/package.json
(cd build/web && zip -qr ../web.zip .)
```

## Deploy

Ask the user before every `terraform apply` and every upload.

1. Upload `dist/client/assets` to the bucket's `assets/` folder with
   `--cache-control "public,max-age=31536000,immutable"`. Upload the other files
   in `dist/client` with a short cache time. On the first deploy, the bucket
   does not exist yet, so apply Terraform first.
2. Apply Terraform, to update the application Lambda.
3. Open the site, sign in, and reload a signed-in page.

Upload before you apply, and do not delete the old files. An open tab still asks
for the files of the build it started with.

## Limits to check first

Tell the user before you implement if any of these does not fit:

- The template gives the application 29 seconds per invocation. Check the
  gateway timeout and buffered payload limits against the workload.
- Use this handler with HTTP API payload 2.0. Preserve existing adapters for
  other event formats. Verify cookies survive sign-in, renewal and sign-out.
- Check authenticated HTML before hydration. When shared routes exist, verify
  browser and native requests enforce the same permissions.

## Cache a public page

Pages are not cached by default. To cache a public page, add a CloudFront
behavior for its exact path that forwards no cookies. Never cache a signed-in
page or `/v1`.
