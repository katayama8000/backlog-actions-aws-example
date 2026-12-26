# Backlog Actions on AWS

Push to **Backlog Git**, run a test on a dedicated worker, and find the same commit on the dashboard. This example checks a page's title and heading. It never publishes the page.

[Backlog Actions](https://github.com/katayama8000/backlog-actions) is an unofficial technology preview. Use a trusted test repository and an isolated environment.

## Choose a setup

| Goal | Where it runs | Guide |
| --- | --- | --- |
| Try a real Backlog push without AWS | Docker Compose on one machine | [ローカルで試す](local/GUIDE.ja.md) |
| Host CI in your AWS account | Two EC2 instances in an existing VPC | [AWS に導入する](aws/GUIDE.ja.md) |
| Check the infrastructure template only | Floci on your machine | [CloudFormation を確認する](local/GUIDE.ja.md#floci) |

**Verified locally** with a real Backlog Git webhook and a Docker worker. The [AWS template](aws/stack.yaml) creates billable resources. The full AWS setup still needs a live pilot.

## What happens after a push?

```mermaid
flowchart TB
  Dev["Developer"] -->|git push| Git["Backlog Git"]
  Git -->|HTTPS webhook| Server["Server · queue"]
  Worker["Worker"] -->|Claim job and report result| Server
  Worker -->|SSH checkout| Git
  Worker -->|Run in Docker| Job["node test.js"]
  Server --> DB[("SQLite")]
  Dashboard["Dashboard"] -->|Read results| DB
```

## Try the test on your computer

With Git and Node.js installed, run the following commands. This checks the page without starting any services.

```sh
git clone https://github.com/katayama8000/backlog-actions-aws-example.git
cd backlog-actions-aws-example
node test.js
```

Expected output: `Site checks passed`

## Connect a test repository

After setting up the server and worker, copy these files into your Backlog Git repository, keeping the paths intact.

| File | Purpose |
| --- | --- |
| [`.backlog/workflows/ci.yml`](.backlog/workflows/ci.yml) | Runs the test on push |
| [`test.js`](test.js) | Checks for a non-empty title and heading |
| [`index.html`](index.html) | Provides the page under test |

Follow the [first push walkthrough](FIRST_PUSH.ja.md) to verify a passing run, a deliberate failure and a successful fix.
