#!/bin/sh
# Creates the admin, loads the sample project and runs a first search.
# Runs in the `trial` container; running it again repeats only the search.
set -eu

server=http://palace-server:8080
endpoint=http://localhost:$PALACE_PORT/mcp
question="Why did customers get billed twice?"
expected="charged 312 orders a second time" # from sample-memories.jsonl

fail() { echo "Error: $1" >&2; exit 1; }

# call <tool> <arguments as JSON>
call() {
  response=$(curl -sS --max-time 30 "$server/mcp" \
    -H "Authorization: Bearer $api_key" -H "Content-Type: application/json" \
    -d "{\"jsonrpc\":\"2.0\",\"id\":1,\"method\":\"tools/call\",\"params\":{\"name\":\"$1\",\"arguments\":$2}}")
  case "$response" in
    *'"result"'*) ;;
    *) fail "$1 failed: $response" ;;
  esac
}

if [ ! -f /secrets/api-key ]; then
  echo "Creating the admin..."
  token=$(sed -n 's/^PALACE_BOOTSTRAP_TOKEN=//p' /secrets/palace.env)
  response=$(curl -sS "$server/bootstrap" \
    -H "X-Bootstrap-Token: $token" -H "Content-Type: application/json" \
    -d '{"org_name":"Palace trial","org_slug":"trial","admin_email":"admin@example.com"}')
  key=$(printf '%s' "$response" | sed -n 's/.*"api_key":"\([^"]*\)".*/\1/p')
  [ -n "$key" ] || fail "could not create the admin: $response"
  (umask 077 && printf '%s' "$key" > /secrets/api-key)
fi
api_key=$(cat /secrets/api-key)

if [ ! -f /secrets/loaded ]; then
  echo "Loading the sample project..."
  # Identical memories are stored once, so an interrupted load can restart.
  while IFS= read -r memory; do
    call palace_add_drawer "$memory"
  done < /trial/sample-memories.jsonl
  touch /secrets/loaded
fi

# New memories are embedded in the background, so the answer takes a moment.
tries=0
while call palace_search "{\"query\":\"$question\",\"limit\":3}"; do
  case "$response" in
    *"$expected"*) break ;;
  esac
  tries=$((tries + 1))
  [ "$tries" -lt 60 ] || fail "the sample project is not searchable; see: docker compose logs palace-server"
  sleep 1
done
answer=$(printf '%s' "$response" | grep -o '\\"content\\":\\"[^\\]*' | head -n 1 | sed 's/.*"//')

cat <<TEXT

Palace Server is running, with a sample project loaded.

  You ask:      $question
  Palace finds: $answer

Connect Claude Code:

  claude mcp add --transport http palace $endpoint --header "Authorization: Bearer $api_key"

Connect Cursor or another MCP client:

  {
    "mcpServers": {
      "palace": {
        "url": "$endpoint",
        "headers": { "Authorization": "Bearer $api_key" }
      }
    }
  }

Restart the client, then ask it: "Search Palace: how do we deploy?"

Admin dashboard: http://localhost:$PALACE_PORT/admin (sign in with the same key)
Show this again: docker compose run --rm trial
Remove it all:   docker compose down -v
TEXT
