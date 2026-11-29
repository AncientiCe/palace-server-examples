# Palace Server on DigitalOcean (Terraform)

One `terraform apply` creates a droplet running Caddy and Palace Server, a
managed PostgreSQL database on a private network, firewalls and the DNS
record.

| What | Value |
| --- | --- |
| Good for | Teams that want managed database backups without running Kubernetes |
| Time to deploy | About 15 minutes, most of it waiting for the database |
| Cost | From $29.55/month (see below) |

## What this sets up

- A **VPC** so the droplet and the database talk privately.
- **Managed PostgreSQL** (single node) with daily backups and point-in-time
  recovery by DigitalOcean. Only the droplet may connect. Palace connects as
  `palace_app` over TLS (`sslmode=verify-full` with DigitalOcean's CA), and
  that role cannot bypass row-level security.
- A **droplet** (Ubuntu 24.04) running Caddy (automatic HTTPS) and Palace
  Server as non-root with a read-only filesystem and no capabilities.
  `/metrics` and `/bootstrap` are not reachable from outside.
- A **cloud firewall**: SSH only from your addresses, 80 and 443 from
  everywhere.
- An **A record** in DigitalOcean DNS (optional).

## Costs

Prices checked 2026-11-29, USD per month before tax.
[Droplets](https://www.digitalocean.com/pricing/droplets),
[Managed databases](https://www.digitalocean.com/pricing/managed-databases),
DNS is free.

| Line | Small (default) | Medium |
| --- | --- | --- |
| Droplet | `s-1vcpu-2gb` $12.00 | `s-2vcpu-4gb` $24.00 |
| Weekly droplet backups (20%) | $2.40 | $4.80 |
| Managed PostgreSQL | 1 GiB / 1 vCPU $15.15 | 2 GiB / 1 vCPU $30.45 |
| **Total** | **$29.55** | **$59.25** |

Your Palace license is billed separately. Set `droplet_backups = false` to
drop the backup line; the database has its own backups.

**High availability:** from 30 November 2026, DigitalOcean's Standard
database plans cannot add standby nodes or go above 4 GiB RAM
([DigitalOcean docs](https://docs.digitalocean.com/products/databases/postgresql/details/pricing/)).
For a standby you need their Advanced Edition, which starts at $130/month.
This recipe uses a single Standard node.

## 1. Prepare

- A DigitalOcean API token: `export DIGITALOCEAN_TOKEN=...`
- An SSH key in your DigitalOcean account (its fingerprint).
- Your domain added to DigitalOcean DNS, or set `manage_dns = false` and
  create the A record yourself from the `droplet_ip` output.
- A license key from [palacememory.com](https://palacememory.com/pricing).
- Terraform 1.6+ or OpenTofu.

## 2. Configure

```bash
git clone https://github.com/AncientiCe/palace-server-examples.git
cd palace-server-examples/digitalocean
cp terraform.tfvars.example terraform.tfvars   # edit it
export TF_VAR_license_key='your-license-key'
```

Terraform state holds the generated secrets (database password, JWT secret).
For anything beyond a trial, keep state in an encrypted remote backend such as
a private DigitalOcean Spaces bucket.

## 3. Deploy

```bash
terraform init
terraform apply
```

The droplet waits for the database, creates the extensions and the
`palace_app` role, then starts Palace. Give it a few minutes after `apply`
finishes, then open `https://<your domain>/readyz`.

## 4. Create the first admin

```bash
terraform output -raw bootstrap_command   # edit the three values, then run it
```

Save the `api_key` and `org_id`. The script prints the command that turns
bootstrap off afterwards.

## 5. Connect your team

Follow [Connect clients](https://palacememory.com/docs/connect) with your URL.

## Upgrade

```bash
ssh root@<droplet_ip>
cd /opt/palace
sed -i 's#\(ghcr.io/ancientice/palace-server:\)[0-9.]*#\10.8.2#' docker-compose.yml   # new version
docker compose pull && docker compose up -d
```

## Restore

DigitalOcean restores a managed database to a new cluster
([guide](https://docs.digitalocean.com/products/databases/postgresql/how-to/restore-from-backups/)).
Point `DATABASE_URL` in `/opt/palace/.env` at the new cluster's private host
and run `docker compose up -d`.

## Tested

The Terraform passes `terraform validate`. The cloud-init it renders was run
locally: the database setup (twice, to check it is safe to re-run), the
Compose stack, HTTPS through Caddy, the blocked paths and `bootstrap.sh`. A
full `apply` against a real DigitalOcean account has not run in CI yet. If
`verify-full` fails against your cluster's certificate, set
`db_sslmode = "verify-ca"` and
[open an issue](https://github.com/AncientiCe/palace-server-examples/issues/new/choose).

## Troubleshooting

- **Site not up after a few minutes:** `ssh root@<ip> 'tail -50 /var/log/cloud-init-output.log'`.
- **Palace restarting:** `ssh root@<ip> 'cd /opt/palace && docker compose logs palace-server'`.
- **Something else?** [Open an issue](https://github.com/AncientiCe/palace-server-examples/issues/new/choose).
