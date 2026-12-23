# Try Palace Server on your own machine

One command starts Palace Server and Postgres, creates an admin, loads a small
sample project and runs a first search. Everything stays on your machine.

You need Docker with Compose v2 and a license key. The
[60-day evaluation](https://palacememory.com/trial) is free and needs no card.

## 1. Add your license key

```bash
git clone https://github.com/AncientiCe/palace-server-examples.git
cd palace-server-examples/trial
cp .env.example .env
```

Paste the key after `PALACE_LICENSE_KEY=` in `.env`.

## 2. Start

```bash
docker compose run --rm trial
```

The first run downloads the images. It ends with a search over the sample
project, and the exact settings to connect Claude Code, Cursor or another MCP
client.

## 3. Use it with your agent

Connect a client with the printed settings, restart it and ask:

- "Search Palace: how do we deploy?"
- "Search Palace: why don't we use Elasticsearch?"
- "Save to Palace: we use tabs in the billing service." Then ask about it in a
  new session.

The sample project is in the `sample_shop` wing. Your own memories go wherever
you or your agent file them.

## Good to know

- Palace listens on `localhost` only, over plain HTTP. Postgres is not
  reachable from outside Docker.
- The secrets are generated on the first run and stay in the `trial_secrets`
  Docker volume, with the admin key. Anyone who can use Docker on this machine
  can read them, so treat this setup as a trial.
- To stop: `docker compose stop`. To start again:
  `docker compose up -d palace-server`.
- To delete the trial and all its memories: `docker compose down -v`.

## Ready for your team?

Use the [Docker Compose setup](../compose/) for HTTPS on your own domain, or
[another setup](../README.md) for your infrastructure. Each developer should
have their own key there.

## Troubleshooting

- **"palace-server is unhealthy" or it keeps restarting:** run
  `docker compose logs palace-server`. A wrong or expired license key stops
  startup. Correct it in `.env` and run the trial command again.
- **Port 8080 is taken:** set `PALACE_PORT` in `.env`.
- **Something else?**
  [Open an issue](https://github.com/AncientiCe/palace-server-examples/issues/new/choose).
