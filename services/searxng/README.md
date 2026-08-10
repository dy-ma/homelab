# SearXNG

Private metasearch backend for Hermes and other local services. The container
listens only on the Mac's loopback interface and is not exposed to the LAN.

## Initial setup

Create the ignored local environment file and generate its secret:

```sh
cp .env.example .env
secret="$(openssl rand -hex 32)"
sed -i '' "s/replace-with-a-random-secret/$secret/" .env
```

Start the stack from this directory:

```sh
docker compose up -d
```

Verify the JSON search API required by Hermes:

```sh
curl --get http://localhost:8888/search \
  --data-urlencode 'q=hermes agent' \
  --data 'format=json'
```

Configure Hermes to use `http://localhost:8888` as its SearXNG URL.

## Operations

```sh
docker compose ps
docker compose logs -f searxng
docker compose pull
docker compose up -d
docker compose down
```

Configuration is tracked in `settings.yml`. The secret in `.env` and the
named Docker volume containing cache data are intentionally not tracked.
SearXNG provides search results only; configure a separate Hermes extraction
backend when full webpage extraction is required.

The stack currently follows the upstream `latest` container tag. Treat
`docker compose pull` as a deliberate upgrade and verify search afterward.
