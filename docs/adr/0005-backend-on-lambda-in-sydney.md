# The backend runs on AWS Lambda in Sydney, behind the existing CloudFront

This replaces ADR 0004 (backend on Google Cloud Run in Tokyo). The backend now runs on AWS Lambda in `ap-southeast-2` (Sydney). Lambda runs the same Docker image as before: the image is stored in ECR, and the AWS Lambda Web Adapter runs Express inside Lambda without code changes. The function has a reserved concurrency of 1, so at most one instance runs at a time. It is served under `/api/*` on the CloudFront distribution that already serves the client, so the browser sees one origin. Everything is described in Terraform.

Three things changed since ADR 0004. First, the owner's priority is AWS experience: recent interviews asked for it, and Lambda, ECR, IAM roles and CloudWatch come up in New Zealand job ads more often than Cloud Run. Second, the app only has to run until the owner finds a job, then it is shut down with `terraform destroy`, so long-term upkeep doesn't matter. Third, the two reasons ADR 0004 gave against Lambda turned out not to apply:

- **Request body limit (about 6 MB).** A real recorded answer of 1 minute 55 seconds is 1,777,066 bytes, about 124 kbit/s. The 25 MB cap was Groq's file limit, not something answers need. To be safe, assume the body is base64-encoded on its way into Lambda, which leaves about 4.5 MB of audio, or about 4.5 minutes. Interview answers are usually under 3 minutes.
- **In-memory rate limits across instances.** The account's Lambda concurrency limit in Sydney is 400, so the function can reserve a concurrency of 1. With one instance, the in-memory counters are correct.

The function is in Sydney because the account can't use Lambda or ECR anywhere else: a service control policy on the account denies them in every other region (checked with the CLI in `ap-northeast-1` and `us-east-1`). The database stays in Tokyo. Each query now crosses Sydney to Tokyo and back, roughly 0.1 seconds, so a page that makes a few queries is about 0.3 to 0.5 seconds slower. That is accepted for now: the only user is the owner, and AI scoring already takes many seconds. If it matters later, the fix is to move the Supabase project to Sydney.

## Considered Options

- **Google Cloud Run in Tokyo** (ADR 0004). Replaced: it works, but it isn't AWS.
- **Lambda in Tokyo, next to the database.** Not possible: the service control policy denies Lambda and ECR there.
- **EC2 (a small `t4g` instance running Docker).** Rejected: about US$11 a month from the free plan credit, HTTPS needs a domain and a certificate, and the owner would have to patch and restart the server.
- **ECS on Fargate.** Still deferred, for the reason in ADR 0004: the load balancer alone costs more than ten US dollars a month.
- **App Runner.** Not possible: closed to new customers since 30 April 2026.

## Consequences

- One CloudFront domain serves both the client and `/api/*`, so in production the browser makes same-origin requests and CORS isn't involved. `CLIENT_ORIGIN` still matters for local development (`localhost:5174` calling `localhost:3009`). The client's `VITE_API_URL` can be empty in production, so requests go to `/api/...` on the same domain.
- Answers need a length limit: the recorder should stop at about 4 minutes, and the server's upload limit should drop from 25 MB to match, so a long answer fails with a clear message instead of a Lambda error.
- Rate-limit counters live in memory, so they reset when Lambda starts a new instance after being idle. The limits are weaker than on an always-on server. The Anthropic Console monthly spend limit is the backstop.
- Cold starts: the first request after a quiet period waits while Lambda starts the container. This only ever costs the owner, because the Demo Interview makes no API calls.
- Lambda supports `arm64`, the Mac's architecture, so the image built on the laptop can run as it is.
- To check before going live:
  - CloudFront waits 30 seconds for the origin by default (60 at most without a quota increase). Scoring was measured locally with real model calls: a 70-word answer took 18.5 to 19.5 seconds (three runs), and a 330-word STAR answer took 29.2 seconds, so the time grows with the answer. Lambda in Sydney adds a cold start and slower database queries, and a 4-minute answer is longer still. So the `/api/*` behaviour sets the origin response timeout to 60 seconds. If the longest answers still pass 60 seconds, the client calls the function URL directly instead.
  - Choose how the function URL is protected. CloudFront can sign requests to it (origin access control), but then POST requests must carry a hash of their body. The other option is a public function URL that relies on the app's own JWT checks and rate limits.
  - Choose where secrets live. Lambda environment variables set from Terraform would put the values into the Terraform state. SSM Parameter Store `SecureString` values are free; Secrets Manager costs about US$0.40 per secret a month.
- The AWS free plan ends on 2 May 2027. If the job search is still going on then, the account must be upgraded, or it is deleted 90 days later, client included.
