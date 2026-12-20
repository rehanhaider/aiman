# Serverless on AWS

Use this config when the project runs on AWS Lambda. If it runs anywhere else,
ask the user how to host it.

```text
Browser ─► CloudFront ─┬─► S3                              JS, CSS, fonts, images
                       └─► REST API Gateway ─┬─► API Lambda    /v1/...
                                             └─► web Lambda    every page
Mobile app ─► the same CloudFront address, /v1/...
```

- Use a REST API Gateway, not an HTTP API.
- The web Lambda holds no backend logic and has no database access. When it
  builds a page, it gets the data from `/v1`.
- The site and the API share one address, so the login cookie works on both and
  no CORS setup is needed.

## Files

| Copy                                | To                                               |
| ----------------------------------- | ------------------------------------------------ |
| `assets/serverless/main.tf`         | the project's Terraform folder                   |
| `assets/serverless/web-handler.mjs` | the web app, packaged as `handler.mjs`           |

Keep the project's own Terraform state, provider, and tags. If the project uses
another tool, such as CDK, build the same resources with it. Do not add
Terraform beside it.

List every file in the web app's `public/` folder in `static_paths`. A path that
is missing there goes to the web Lambda.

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
2. Apply Terraform, which updates both Lambdas.
3. Open the site, sign in, and reload a signed-in page.

Upload before you apply, and do not delete the old files. An open tab still asks
for the files of the build it started with.

## Limits to check first

Tell the user before you implement if any of these does not fit:

- **29 seconds.** API Gateway stops waiting then. A longer job must return at
  once and finish in the background, or use another setup.
- **An existing API behind something else.** REST API Gateway sends a different
  event format from a Lambda function URL or an HTTP API. The API's Lambda entry
  point may need a change.
- **6 MB.** A Lambda cannot take or return more in one call. Upload and download
  large files through S3.
- **Text only.** Files sent or returned through API Gateway get corrupted in this
  setup. Use S3 for them too.

## Cache a public page

Pages are not cached by default. To cache a public page, add a CloudFront
behavior for its exact path that forwards no cookies. Never cache a signed-in
page or `/v1`.
