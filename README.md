# Palace Server examples

Ready-to-run setups for [Palace Server](https://palacememory.com), shared
memory for coding agents that you host yourself. Pick the one that matches
your infrastructure, follow its README, and your team is connected in under
half an hour.

You run it, you own the data, and you pay your cloud provider directly.

| Setup | Best for | Infra cost from | Guide |
| --- | --- | --- | --- |
| Trial on your own machine | A first look: one command, sample data included | Free (your machine) | [trial/](trial/) |
| Docker Compose on one machine | Teams up to about 25 | $12/month (any 2 GB VM) | [compose/](compose/) |
| DigitalOcean (Terraform) | Small teams on DigitalOcean; Postgres on the droplet or managed | $14.40/month ($29.55 with managed Postgres) | [digitalocean/](digitalocean/) |
| AWS (Terraform, ECS Fargate + RDS) | Teams on AWS, managed containers and database | $112.74/month (us-east-1) | [aws/](aws/) |
| Google Cloud (Terraform, Cloud Run + Cloud SQL) | Teams on GCP, managed containers and database | $225.59/month (us-central1) | [gcp/](gcp/) |
| Azure (Terraform, Container Apps + PostgreSQL Flexible Server) | Microsoft shops, often with Entra ID for SSO | $76.53/month (East US, idle-rate billing; see guide) | [azure/](azure/) |
| Kubernetes (Helm) | Teams already on EKS, GKE, AKS, DOKS or k3s | Your cluster | [kubernetes/](kubernetes/) |
| Kubernetes (plain kubectl) | The same, as plain YAML for `kubectl apply -k`, or for GitOps later | Your cluster | [kubernetes/manifests/](kubernetes/manifests/) |
| Air-gapped (no internet) | Restricted networks, annual licenses | Your machine | [airgapped/](airgapped/) |
| Linux without Docker (systemd) | Servers where Docker isn't allowed | $12/month (any 2 GB VM) | [linux-systemd/](linux-systemd/) |

Prices checked 2026-11-29, USD before tax. Each guide links its sources.
The Palace license is billed separately: see
[pricing](https://palacememory.com/pricing).

## Every setup except the trial includes

- HTTPS, with automatic certificates (or your own certificate when
  air-gapped).
- Palace Server as a non-root user. Where the platform allows it, also with a
  read-only filesystem and no Linux capabilities (Cloud Run and Azure
  Container Apps have no setting for those).
- PostgreSQL with pgvector, reachable only by Palace. Palace connects as a
  role that cannot bypass row-level security.
- `/metrics` and `/bootstrap` blocked from outside.
- Upgrade, backup and restore steps.

## Running something different?

Nomad, Hetzner, OpenShift, another IaC tool?
[Request a setup](https://github.com/AncientiCe/palace-server-examples/issues/new?template=request-a-setup.yml).
Requests with the most 👍 get built next. Already running Palace somewhere
not listed here?
[Share your setup](https://github.com/AncientiCe/palace-server-examples/issues/new?template=share-your-setup.yml).

Never paste license keys, passwords, tokens or database URLs in an issue.

## Documentation

- [Palace docs](https://palacememory.com/docs): connect clients, SSO, admin API.
- [Deploy guides](https://palacememory.com/deployment) on the website mirror this repo.

## License

The files in this repository are MIT licensed. Palace Server itself is
commercial software and needs a license key.
