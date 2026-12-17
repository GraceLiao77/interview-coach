# interview-coach

Mock interview platform for **non-native English-speaking engineers** job-hunting overseas (initial market: New Zealand). Core differentiators: ESL-tailored language feedback + cross-session weakness tracking. NOT a generic AI mock interview tool. First user = the developer (Chinese-native, seeking Frontend/Full-Stack roles in Auckland).

## Tech stack (FIXED — do not change)

- **Client**: React + Vite + TypeScript (`client/`), deploys to **AWS** (S3 + CloudFront)
- **Server**: Express 5 + TypeScript, NOT Next.js (`server/`), runs with `tsx`, deploys as a Docker container image (ECR) to **AWS Lambda** with the Lambda Web Adapter, in Sydney `ap-southeast-2` (the account can only use Lambda there; the Supabase DB stays in Tokyo `ap-northeast-1`, about 0.1 s per query, accepted), reserved concurrency 1, served under `/api/*` on the client's CloudFront (ADR 0005, which replaces ADR 0004's Cloud Run)
- **DB**: PostgreSQL on Supabase + Prisma 6 (`server/prisma/schema.prisma`); pooled `DATABASE_URL` (6543, pgbouncer) + `DIRECT_URL` (5432) for migrations
- **Auth**: JWT (`jsonwebtoken`, 7d expiry) + bcryptjs; `requireAuth` middleware sets `req.userId`
- **AI**: Claude API (analysis/questions/evaluation — output MUST be strict JSON, no markdown fences); **Groq-hosted** Whisper `whisper-large-v3-turbo` (authoritative transcription). Two independent mock flags: `MOCK_AI` (Claude) and `MOCK_TRANSCRIPTION` (Groq)
- One repo, `client/` + `server/` installed independently (each has its own `package.json` and `node_modules`), `shared/` is plain source imported via path aliases. **No workspace tooling** — don't add pnpm/npm workspaces, Nx or Turborepo
- TypeScript **strict mode** everywhere; TS 7 (`baseUrl` removed — `paths` are tsconfig-relative)

## Conventions

- All API request/response types live in `shared/types.ts`, imported as `@shared/types` (tsconfig `paths` on server; Vite `resolve.alias` + `fs.allow` on client)
- Server env: `server/.env` (gitignored) — `DATABASE_URL`, `DIRECT_URL`, `JWT_SECRET`, `PORT`. Loaded via `process.loadEnvFile()` in `src/env.ts` only if the file exists (Docker, Lambda and CI have no `.env`; the platform sets the env vars). `env.ts` must stay the first import in `index.ts`
- Zod validation on every route input; error responses are `{ error: string }` (`ApiError`)
- Session queries always scoped by `userId` (ownership check + lookup in one query)
- Login/register share one generic 401 message — never reveal whether an email exists
- **Never use `console.log` in production code** — use the logger in `server/src/utils/logger.ts`
- Client tsconfig has `erasableSyntaxOnly` — no TS parameter properties or enums

## Commands

- Server dev: `cd server && npm run dev` (port 3009)
- Client dev: `cd client && npm run dev` (port 5174; 5173 is taken by another local project)
- Typecheck: `npx tsc --noEmit` (server) / `npx tsc -b` (client)
- Migrations: `cd server && npm run prisma:migrate <name>` (runs `prisma migrate dev --name <name>`; check the name before running, because an applied migration can't be renamed)
- Eval harness: `cd server && MOCK_AI=true npm run eval` (free, canned output) / `MOCK_AI=false npm run eval -- --model <id> [--only <case-id>] [--runs N]` (real model calls, costs money). Set `MOCK_AI` explicitly: `server/.env` defaults it to `true`, and the command line overrides `.env`. Run a one-case `--only` canary before a full paid run; commit a prompt change together with the baseline it produced

## Progress (dev order — one new concept per step)

- [x] 1. Minimal loop: Express `/api/health` + client fetch + CORS
- [x] 2. Prisma + Supabase; Session/Question CRUD
- [x] 3. JWT register/login + `requireAuth`; client AuthContext + Login/Register/Sessions pages
- [x] 4. Claude + Whisper: generate questions → voice answer → transcribe → three-axis scoring (Content / Language / Delivery — never one collapsed total; language feedback must name the error pattern, e.g. Chinese-L1 transfer, with original → native rewrite). Voice is **Chrome-only** (deliberate MVP trade-off, no mimeType negotiation)
- [x] 5. Eval harness — labelled test set, scoring rubric, regression run before any prompt change (v1 covers the scoring prompt only). Baseline: `eval/baselines/claude-sonnet-5-5.json`. Queued prompt changes: #3 very short answers, #4 ignore spelling/capitalisation, #5 `[GAP]`/`[SENIOR]` exemplar, #6 polished version keeps the meaning
- [x] 6. Cost guardrails, before anything goes public (ADR 0002): AI routes only for Allowed Accounts, a no-sign-in Demo Interview for everyone else, `express-rate-limit` on auth and AI routes, and an Anthropic Console monthly spend limit. BYOK and charging are deferred until other people want to use the app
  - [x] `User.isAllowed` (default false), carried in the JWT; `requireAllowed` → 403 on AI routes
  - [x] Rate limits (`middleware/rateLimits.ts`)
  - [x] D1 `GET /sessions/:id` returns each question's `latestAttempt` · D2 client shows saved answers/reports, New/Practised tabs · D3 `npm run demo:export -- --session <id>` → `client/src/demo/demoInterview.json`
  - [x] D4 public read-only `/demo` (`DemoPage.tsx`, no RequireLogin, no API calls): `Interview` fetches, `InterviewView` draws; `readOnly` hides Generate, Record and Submit. Demo transcription stays off (a public endpoint would expose the Groq key)
  - [x] D5 Sign-up closed (ADR 0003): `REGISTRATION_OPEN = false` on the server (register → 403) and the client (`/register` → `/login`); the login page says "Sign-up is invite-only for now. Just looking? Try the demo."
  - [x] Generate Questions shows its error on the page instead of `console.log` (state lives in `Interview`, passed to `InterviewView` as a prop); `api()` turns a failed `fetch` into "Can't reach the server…"
  - [x] Create Interview: job description required (button disabled while empty; server Zod rejects a blank one) and no double submit (button disabled and shows "Creating…" while the request is in flight); Delete likewise (`deletingId` disables only that card's button and shows "Deleting…")
  - Deferred to step 7: the Anthropic Console monthly spend limit (owner's call: the app only runs locally for now, so only the owner can reach the AI routes)
  - Later: Vitest + TDD on the client (start with a pure `filterQuestions` function); fix the login timing attack (dummy bcrypt hash when the email doesn't exist); `@@index([questionId, createdAt])` on Answer, checked with EXPLAIN ANALYZE
- [ ] 7. Deploy (ADR 0005): Terraform for S3 + CloudFront (client) and Lambda (server); GitHub Actions CI runs both typechecks and the mock eval on every push
  - [x] CI (`.github/workflows/ci.yml`, on push to main): client lint + `npm run build` (tsc -b + vite build); server `prisma generate` + `tsc --noEmit` + mock eval. Fake keys only, set in the job's `env:`, the same way Lambda will get real ones
  - [x] 7a Docker: a server `Dockerfile` (build context is the repo root, because the image needs `shared/`). The `.env` stays on the laptop, never in the image. From the repo root:
    - Build: `docker build -f server/Dockerfile -t interview-coach-server .` (the image is a snapshot: rebuild and rerun after a code change)
    - Run: `docker run --rm --env-file server/.env -p 3009:3009 interview-coach-server`. Values in `.env` must not be quoted: Node strips quotes, `--env-file` doesn't. Stop `npm run dev` first (same port)
    - `node:22-slim` has no OpenSSL, which Prisma needs to reach the database, so the Dockerfile installs it. Test a login, not only `/api/health`, which never touches the database
    - The image builds for the Mac's arm64, which Lambda supports (set the function's architecture to `arm64`)
    - [x] `env.ts` starts without a `.env` file (`existsSync` first); a missing variable still fails with a message for both places; CI no longer copies `.env.example`
  - [ ] 7b Terraform basics + client on S3 + CloudFront; the client's API base URL comes from `VITE_API_URL` instead of `localhost:3009`
    - [x] Step 1: `terraform/client` creates the client's S3 bucket (`interview-coach-client-bucket-<account id>`, Sydney). Local state (`terraform.tfstate`, gitignored); the lock file is committed. A bucket can't be renamed, so changing its name is a `-/+` replace
    - [x] Step 2: bucket private (`aws_s3_bucket_public_access_block`) + an OAC + a CloudFront distribution in front of it (`d1a877ysnr2yg3.cloudfront.net`, applied). The OAC was renamed after apply, so a `moved` block keeps it
    - [x] Step 3: bucket policy (`aws_iam_policy_document` + `aws_s3_bucket_policy`): only `s3:GetObject` on `bucket-arn/*`, only for the CloudFront service, only when `AWS:SourceArn` is this distribution (no `ListBucket`, so a missing file is a 403, not a 404)
    - [x] Step 4a: SPA routes: `custom_error_response` turns S3's 403 into `/index.html` with a 200 (a rewrite, not a redirect, so React Router still sees `/demo`). Site live at https://d1a877ysnr2yg3.cloudfront.net, `/demo` works
    - [x] Step 4b: upload by hand: `cd client && npm run build && aws s3 cp dist s3://<bucket_name>/ --recursive` (bucket name from `terraform output bucket_name`)
    - [x] Step 4c: `cd client && npm run deploy` (package.json can't hold comments, so the why is here). Steps, joined with `&&` so a failed step stops the rest:
      1. `npm run build`. With `;` instead of `&&`, a failed build that has already emptied `dist/` would reach step 2, and `sync --delete` would empty the bucket
      2. `aws s3 sync dist s3://<bucket>/ --delete --exclude 'index.html' --cache-control 'max-age=31536000, public'`: hashed files get a new name when their content changes, so they can be cached for a year. `--delete` removes old hashed files; `--exclude` keeps `index.html` out of both the upload and the delete. `sync` skips unchanged files, so their headers aren't rewritten either
      3. `aws s3 cp dist/index.html s3://<bucket>/ --cache-control 'no-cache'`: `index.html` keeps its name, so browsers must check for a new one every time. Uploaded after the assets, so it never points at a JS file that isn't there yet
      4. `aws cloudfront create-invalidation --distribution-id <id> --paths '/*'`: CloudFront caches per URL (`/`, `/index.html` and `/demo` are separate entries), so `/*`, not just `/index.html`. The first 1000 paths a month are free. Quoted, or the shell expands `/*` to the root folder
      - Bucket and distribution id: `terraform output bucket_name` / `distribution_id`. Check a deploy with `curl -sI <url> | grep -iE "x-cache|cache-control"` and `aws s3api head-object --bucket <bucket> --key index.html`; check the page in a private window, since the browser has its own cache
    - [ ] Step 5: `VITE_API_URL` (login still calls `localhost:3009`; needs the backend on Lambda first. Same CloudFront domain, so it can be empty in production)
    - AWS access (owner's Mac): new free-plan account with no root user; sign-in is an AWS Builder ID via Google + passkey. CLI is the official installer (not Homebrew: its Python broke `aws login`); `aws login` gives temporary credentials for `AccountFullAccessRole`; CLI default region `ap-southeast-2`. Re-run `aws login` on `ExpiredToken`
  - [ ] 7c Server on Lambda in Sydney (ADR 0005): ECR repository → push the image → Lambda function (container image, `arm64`, Lambda Web Adapter, reserved concurrency 1) → function URL → CloudFront `/api/*` behaviour. Scoring measured locally with real calls: 18.5–19.5 s for a 70-word answer, 29.2 s for a 330-word one, so the `/api/*` behaviour needs an origin response timeout of 60 s (the default is 30 s, 60 is the most without a quota increase). Check first: how the function URL is protected, where secrets live (SSM Parameter Store `SecureString` is free)
    - [x] Step 1: `terraform/server` (its own state, separate from `terraform/client`) creates the ECR repository `interview-coach-server` in Sydney (applied; `terraform output repository_url`). `IMMUTABLE` tags: each image is tagged with its git commit hash (commit first, then build, so the tag is true), never `latest`, which an immutable repository refuses to overwrite. `scan_on_push` checks for known vulnerabilities. `force_delete = true`, so `terraform destroy` removes the images too (they can be rebuilt from git)
    - [ ] Step 2: push the image: `aws ecr get-login-password | docker login --username AWS --password-stdin <registry>` (expires after about 12 hours), tag with the full repository URL + commit hash, `docker push`. Then add the Lambda Web Adapter to the Dockerfile
    - [x] `CLIENT_ORIGIN` env var replaces the hardcoded CORS origin (`required`, so a missing value fails at startup, not in the browser). Only matters locally once the API shares the CloudFront domain
    - [ ] Answer length limit: a real 1 min 55 s answer is 1.78 MB (about 124 kbit/s); Lambda's request limit is about 6 MB, maybe base64-encoded, so stop recording at about 4 minutes and lower multer's 25 MB limit to match
  - [ ] 7d CI deploys on push to main. First move Terraform state from the local `terraform.tfstate` to a remote S3 backend with locking, because CI can't read state on the owner's laptop (and a lost laptop would mean Terraform forgets every resource)
  - [ ] Before the first public deploy: set the Anthropic Console monthly spend limit (deferred from step 6)
  - Optional later: deploy the same image to AWS ECS Fargate with Terraform, then `destroy` (learn ECS for a few dollars)
- [ ] 8. RAG question bank: a Python ingestion script (official APIs only, no scraping), chunking, embeddings in Supabase `pgvector`, and retrieval grounding question generation. Retrieval quality is measured with the eval harness (recall@k)
- [ ] 9. MCP server exposing scoring as tools, so an interview can be practised from inside Claude
- [ ] 10. Cost telemetry: per-call token accounting from `response.usage`, tiered model selection, prompt caching
- [ ] 11. Resume upload (PDF) + JD match analysis (match score, missing skills → priority question topics)
- [ ] 12. Cross-session weakness profile + targeted drills, plus an interviewer agent that asks follow-up questions using tools (weakness profile, question bank)

Every step has to answer "what does this do for the user?". Adding a feature only so it can go on a CV is out of scope.

Domain vocabulary lives in `CONTEXT.md` — use its terms (e.g. **Interview**, not "session", in prose).

## MVP constraints

- Excluded: payments, community, email notifications, admin dashboard
- Voice answering: live transcript is a toggle, OFF by default (waveform/timer only while speaking); Web Speech API for optional preview, Whisper after answer ends as authoritative text
- Two optimized answer versions: "polished" (user's own content, fixed language) + "structural exemplar" (annotated gaps, not a memorisable model answer)
- Per-user rate limiting (one full session ≈ NZ$0.5–2 in API costs)
