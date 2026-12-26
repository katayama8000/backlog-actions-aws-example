# Run Backlog Actions on AWS

**[日本語ガイド · Backlog Git に push して AWS 上で自動テストする](aws/GUIDE.ja.md)**

Host [Backlog Actions](https://github.com/katayama8000/backlog-actions) in your AWS account. Developers push to Backlog Git, a dedicated worker tests the commit, and the dashboard shows the result. This independent technology preview is for trusted test repositories only.

```mermaid
flowchart LR
  D["Developer"] -->|push main| Git["Backlog Git"]
  Git -->|HTTPS webhook| A["EC2 · Receiver and dashboard"]
  A <--> DB[("SQLite on EBS")]
  W["EC2 · Dedicated worker"] -->|private HTTPS · claim and report| A
  W -->|SSH checkout| Git
  W -->|act| J["Offline Docker job · node test.js"]
  Admin["Administrator"] -->|SSH tunnel| A
```

The [CloudFormation template](aws/stack.yaml) creates two billable EC2 hosts, encrypted disks, security groups and an Elastic IP in an existing VPC. Follow the [setup guide](aws/GUIDE.ja.md) to install the release, configure HTTPS and connect Backlog. This topology has been checked locally and still needs an AWS pilot.

## Try the sample

Clone this example on your workstation.

```sh
git clone https://github.com/katayama8000/backlog-actions-aws-example.git
cd backlog-actions-aws-example
node test.js
```

Copy these three files into the same paths on a trusted Backlog Git test branch configured as `main`.

- [Workflow](.backlog/workflows/ci.yml)
- [Node test](test.js)
- [Page under test](index.html)

Push a commit and match its SHA with **Site checks passed** on the dashboard. The push runs tests only.

## Local rehearsal

[Try the local setup (Japanese)](local/GUIDE.ja.md) to check the CloudFormation template in Floci and run the CI services separately in Docker Compose. Neither step provisions real AWS resources.
