# Backlog Actions × Floci

Test a static page with [Backlog Actions](https://github.com/katayama8000/backlog-actions) and publish the tested Git revision to [Floci](https://github.com/floci-io/floci), a local AWS emulator. The page displays the deployed commit SHA. No AWS account or Backlog account is required.

This is an independent, unofficial demo for trusted local code. Run it manually. Pushing to GitHub does not deploy anything.

## Local architecture

```mermaid
flowchart LR
  subgraph Host["Local machine"]
    Git["Git · main"] -->|commit SHA| Script["deploy.sh"]
    Script -->|simulated push| CI["Backlog Actions v0.2.0 · 8080"]
    CI -->|checkout and run via act| Job
    Job -->|test result| CI
    CI --> DB[("Temporary SQLite")]
    DB -->|verify passed SHA| Script
    subgraph Docker["Docker Engine"]
      Job["Offline CI job · node test.js"]
      S3["Floci S3 · demo-site"]
    end
    Script -->|PUT tested HTML on success| S3
    Browser["Browser"] -->|GET via 127.0.0.1:14566| S3
  end
```

The host script coordinates CI and deployment. The job has no Docker socket or external network access. The host needs Docker access and internet connectivity to download the checksum-pinned CLI and container images. The script uses dummy credentials only with Floci. It removes its temporary database and stops the receiver on exit. Floci stays running.

## Run

Use macOS or Linux on arm64 or amd64, Bash, Git, Docker with Compose v2, [act](https://github.com/nektos/act) (tested with 0.2.99), SQLite CLI, shasum and curl with AWS SigV4 support. Linux binaries target Ubuntu 24.04 with glibc. Keep ports 8080 and 14566 free. Run one deployment at a time.

```sh
git clone https://github.com/katayama8000/backlog-actions-floci-demo.git
cd backlog-actions-floci-demo
# OrbStack users with a non-default Docker socket can set:
# export DOCKER_HOST="unix://$HOME/.orbstack/run/docker.sock"
./deploy.sh
```

Open [the local preview](http://127.0.0.1:14566/demo-site/index.html). Compare its SHA with `git rev-parse main`. The script also compares the downloaded page byte for byte with the rendered file.

Edit `index.html`, commit on local `main` and run the script again. Uncommitted page edits are excluded. To test the failure path, commit a page without the `REVISION` placeholder. The [workflow](.backlog/workflows/ci.yml) fails before upload, leaving the previous page in place. Restore the placeholder and commit again.

Stop the demo with `docker compose down`. Treat the emulated bucket as disposable.

## AWS deployment reference

```mermaid
flowchart LR
  Git["Backlog Git"] -->|webhook| Receiver["HTTPS receiver + SQLite"]
  Worker["Dedicated CI worker"] -->|claim job and report result| Receiver
  Worker -->|test| Job["Isolated job"]
  Receiver -.->|approved SHA and result| Deploy["Trusted deployment service"]
  Git -->|fetch approved revision| Deploy
  Deploy -->|limited IAM role · PutObject| Bucket[("Private S3 bucket")]
  Browser["Browser"] -->|HTTPS| CDN["CloudFront"]
  CDN -->|Origin Access Control| Bucket
```

This second diagram is a proposed production design. The approval handoff, deployment service, IAM role and CloudFront distribution are outside this demo. Keep production credentials off the CI worker. A real deployment should verify the approved revision, keep the bucket private and plan for cache invalidation and rollback. The local test checks HTML markers and upload integrity only.
