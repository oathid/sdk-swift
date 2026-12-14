#!/bin/sh
# The test stack of the end-to-end tests on macOS (SDK plan, section 5.3): the
# server binary of an oathid/oathid release, PostgreSQL 17 and Mailpit. GitHub-hosted
# macOS runners have no service containers, thus the stack runs on the runner.
#
#   scripts/e2e/stack.sh start <server version>   for example v0.9.2
#   scripts/e2e/stack.sh configure
#   scripts/e2e/stack.sh stop
#
# start:
#   1. Downloads oathid_<version>_darwin_arm64.tar.gz, checksums.txt and
#      checksums.txt.sig of the release. Examines the signature of checksums.txt
#      with scripts/e2e/oathid-cosign.pub (cosign, key, no transparency log),
#      then the checksum of the archive. A failure stops the script.
#   2. Starts PostgreSQL 17 on port 55432: Homebrew (default) or Docker
#      (E2E_POSTGRES=docker, data on tmpfs).
#   3. Starts Mailpit (SMTP 1025, HTTP 8025): the release binary, examined with
#      its SHA-256.
#   4. Starts "oathid serve --role=all --seed-dev": public listener :8000 (the
#      issuer of the seed is http://localhost:8000), admin listener :8081.
# configure:
#   Uses the Admin API with the development key: a risk policy that does not
#   block the many sign-ins of the tests, and the WebAuthn origins.
# stop:
#   Stops the processes and removes the Docker container (docker rm -f -v).
#
# The state (binaries, logs, PIDs, data) is in E2E_DIR (default .e2e/ in the
# repository, which git ignores). The variables:
#   E2E_POSTGRES     brew (default) or docker
#   COSIGN           the cosign binary (default: cosign on PATH, else a download)
set -eu
root=$(cd "$(dirname "$0")/../.." && pwd)
dir=${E2E_DIR:-$root/.e2e}
mkdir -p "$dir/bin" "$dir/logs"
admin_key=oak_dev_local_only_0000000000000000
admin=http://localhost:8081/admin/v1
pg_port=55432

# Pinned tools. The SHA-256 of cosign comes from cosign_checksums.txt of its
# release. Mailpit publishes no checksums: the value is the SHA-256 of the
# release asset, taken one time from GitHub.
cosign_version=v2.6.6
cosign_sha256=0f2d189dcedbd5da8025072ab7ba27d76687164bf5f60ea3601050cc173363e4
mailpit_version=v1.35.1
mailpit_sha256=b4a10f859ceaef30f19aa320571a4ea0c885d127e67dcede2bb4da66dd15443a

log() { echo "e2e: $*"; }
die() {
  echo "e2e: $*" >&2
  exit 1
}

wait_for() {
  url=$1
  name=$2
  tries=${3:-60}
  i=0
  until curl -fsS -o /dev/null "$url" 2>/dev/null; do
    i=$((i + 1))
    [ "$i" -lt "$tries" ] || die "$name is not ready at $url. Read $dir/logs/."
    sleep 1
  done
  log "$name is ready."
}

cosign_bin() {
  if [ -n "${COSIGN:-}" ]; then
    echo "$COSIGN"
  elif command -v cosign >/dev/null 2>&1; then
    command -v cosign
  else
    if [ ! -x "$dir/bin/cosign" ]; then
      curl -fsSL --retry 3 -o "$dir/bin/cosign" \
        "https://github.com/sigstore/cosign/releases/download/$cosign_version/cosign-darwin-arm64"
      echo "$cosign_sha256  $dir/bin/cosign" | shasum -a 256 -c - >/dev/null || die "the SHA-256 of cosign is not correct."
      chmod +x "$dir/bin/cosign"
    fi
    echo "$dir/bin/cosign"
  fi
}

start_server_binary() {
  version=$1
  number=${version#v}
  release="$dir/release-$version"
  if [ ! -x "$release/oathid" ]; then
    rm -rf "$release"
    mkdir -p "$release"
    base="https://github.com/oathid/oathid/releases/download/$version"
    archive="oathid_${number}_darwin_arm64.tar.gz"
    for file in "$archive" checksums.txt checksums.txt.sig; do
      curl -fsSL --retry 3 -o "$release/$file" "$base/$file" || die "cannot download $file of oathid $version."
    done
    "$(cosign_bin)" verify-blob --key "$root/scripts/e2e/oathid-cosign.pub" --insecure-ignore-tlog=true \
      --signature "$release/checksums.txt.sig" "$release/checksums.txt" 2>"$dir/logs/cosign.log" ||
      die "the signature of checksums.txt of oathid $version is not correct. Read $dir/logs/cosign.log."
    (cd "$release" && grep " $archive\$" checksums.txt | shasum -a 256 -c -) || die "the checksum of $archive is not correct."
    tar -xzf "$release/$archive" -C "$release" oathid
    log "oathid $version: the signature and the checksum are correct."
  fi
  openssl rand -base64 32 >"$dir/master.key"
  (
    cd "$dir"
    OATHID_DATABASE_URL="postgres://oathid:oathid@localhost:$pg_port/oathid?sslmode=disable" \
      OATHID_MASTER_KEY_FILE="$dir/master.key" \
      OATHID_PUBLIC_ADDR=:8000 OATHID_ADMIN_ADDR=:8081 \
      OATHID_SMTP_URL=smtp://127.0.0.1:1025 \
      OATHID_DEV_ADMIN_KEY=$admin_key \
      OATHID_RATE_LIMIT_FLOW=0 OATHID_RATE_LIMIT_OAUTH=0 OATHID_RATE_LIMIT_ADMIN=0 \
      nohup "$release/oathid" serve --role=all --seed-dev >"$dir/logs/oathid.log" 2>&1 &
    echo $! >"$dir/oathid.pid"
  )
  wait_for http://localhost:8000/health/ready "oathid $version" 90
}

start_postgres() {
  case "${E2E_POSTGRES:-brew}" in
    docker)
      docker rm -f -v oathid-sdk-swift-e2e-pg >/dev/null 2>&1 || true
      docker run -d --rm --name oathid-sdk-swift-e2e-pg --tmpfs /var/lib/postgresql/data \
        -e POSTGRES_USER=oathid -e POSTGRES_PASSWORD=oathid -e POSTGRES_DB=oathid \
        -p "$pg_port:5432" postgres:17 >/dev/null
      i=0
      until docker exec oathid-sdk-swift-e2e-pg pg_isready -U oathid -d oathid >/dev/null 2>&1; do
        i=$((i + 1))
        [ "$i" -lt 60 ] || die "PostgreSQL in Docker is not ready."
        sleep 1
      done
      ;;
    brew)
      prefix=$(brew --prefix postgresql@17 2>/dev/null || true)
      if [ -z "$prefix" ] || [ ! -x "$prefix/bin/initdb" ]; then
        HOMEBREW_NO_AUTO_UPDATE=1 HOMEBREW_NO_INSTALL_CLEANUP=1 brew install --quiet postgresql@17 >"$dir/logs/brew.log" 2>&1 ||
          die "brew install postgresql@17 failed. Read $dir/logs/brew.log."
        prefix=$(brew --prefix postgresql@17)
      fi
      rm -rf "$dir/pgdata"
      LC_ALL=en_US.UTF-8 "$prefix/bin/initdb" -D "$dir/pgdata" -U oathid --auth=trust -E UTF8 >"$dir/logs/initdb.log" 2>&1 ||
        die "initdb failed. Read $dir/logs/initdb.log."
      "$prefix/bin/pg_ctl" -D "$dir/pgdata" -o "-p $pg_port -k $dir" -l "$dir/logs/postgres.log" -w start >/dev/null
      "$prefix/bin/createdb" -h localhost -p "$pg_port" -U oathid oathid
      ;;
    *) die "E2E_POSTGRES must be brew or docker." ;;
  esac
  log "PostgreSQL 17 is ready on port $pg_port."
}

start_mailpit() {
  if [ ! -x "$dir/bin/mailpit" ]; then
    curl -fsSL --retry 3 -o "$dir/mailpit.tar.gz" \
      "https://github.com/axllent/mailpit/releases/download/$mailpit_version/mailpit-darwin-arm64.tar.gz"
    echo "$mailpit_sha256  $dir/mailpit.tar.gz" | shasum -a 256 -c - >/dev/null || die "the SHA-256 of Mailpit is not correct."
    tar -xzf "$dir/mailpit.tar.gz" -C "$dir/bin" mailpit
  fi
  nohup "$dir/bin/mailpit" --smtp 127.0.0.1:1025 --listen 127.0.0.1:8025 >"$dir/logs/mailpit.log" 2>&1 &
  echo $! >"$dir/mailpit.pid"
  wait_for http://127.0.0.1:8025/readyz Mailpit
}

admin_call() {
  method=$1
  path=$2
  shift 2
  curl -fsS -X "$method" -H "Authorization: Bearer $admin_key" -H "Content-Type: application/json" "$@" "$admin$path"
}

configure() {
  tenant=$(admin_call GET /tenants | jq -r '.data[] | select(.slug == "dev") | .id')
  [ -n "$tenant" ] || die "the Admin API has no tenant with the slug dev."
  # A risk policy for the tests: one runner signs in many identities in a short
  # time. The default policy blocks 10 identifiers from one IP address in 10 min.
  etag=$(admin_call GET "/tenants/$tenant/risk-policy" -D - -o /dev/null | tr -d '\r' | sed -n 's/^[Ee][Tt]ag: //p')
  admin_call PUT "/tenants/$tenant/risk-policy" -H "If-Match: $etag" -o /dev/null --data '{
    "ip_velocity":{"window_seconds":1,"delay_threshold":1000000,"block_threshold":1000000},
    "identifier_velocity":{"window_seconds":1,"delay_threshold":1000000,"block_threshold":1000000},
    "ip_identifiers":{"window_seconds":1,"delay_threshold":1000000,"block_threshold":1000000},
    "code_guessing":{"max_failures":1000,"lock_seconds":1,"free_codes":1000000,"max_code_wait_seconds":0},
    "delay_ms":0}'
  # The WebAuthn origins: the defaults of the seed, and https://localhost, the
  # origin of an iOS authenticator for the RP ID localhost.
  etag=$(admin_call GET "/tenants/$tenant" -D - -o /dev/null | tr -d '\r' | sed -n 's/^[Ee][Tt]ag: //p')
  admin_call PATCH "/tenants/$tenant" -H "If-Match: $etag" -o /dev/null \
    --data '{"settings":{"webauthn":{"origins":["http://localhost:8000","http://localhost:3001","https://localhost"]}}}'
  log "tenant $tenant: the risk policy and the WebAuthn origins are set."
}

stop() {
  for name in oathid mailpit; do
    if [ -f "$dir/$name.pid" ]; then
      kill "$(cat "$dir/$name.pid")" 2>/dev/null || true
      rm -f "$dir/$name.pid"
    fi
  done
  if [ -d "$dir/pgdata" ]; then
    prefix=$(brew --prefix postgresql@17 2>/dev/null || true)
    [ -z "$prefix" ] || "$prefix/bin/pg_ctl" -D "$dir/pgdata" -m fast stop >/dev/null 2>&1 || true
    rm -rf "$dir/pgdata"
  fi
  docker rm -f -v oathid-sdk-swift-e2e-pg >/dev/null 2>&1 || true
  log "the stack is stopped."
}

# Stops with an error if a port of the stack is in use, for example by a stack of an
# earlier run: else the tests can run against that older server.
ports_free() {
  for port in 8000 8080 8081 8025 1025 "$pg_port"; do
    if nc -z 127.0.0.1 "$port" 2>/dev/null; then
      die "port $port is in use. Run scripts/e2e/stack.sh stop, or stop the process on that port."
    fi
  done
}

case "${1:-}" in
  start)
    [ -n "${2:-}" ] || die "usage: stack.sh start <server version>"
    ports_free
    start_postgres
    start_mailpit
    start_server_binary "$2"
    ;;
  configure) configure ;;
  stop) stop ;;
  *) die "usage: stack.sh start <server version> | configure | stop" ;;
esac
