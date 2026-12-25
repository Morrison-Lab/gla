#!/usr/bin/env bats
# A ref may hold characters that mean something in a URL query: `+` decodes to
# a space, and `#` ends the query. Each template must hand the ref to curl's
# --data-urlencode instead of pasting it after `?ref=` (gla#26).
# These tests run the real curl against a local server and read what arrived.

setup() {
  TEMPLATES="$BATS_TEST_DIRNAME/../../templates"
  REQUESTS="$BATS_TEST_TMPDIR/requests.log"
  PORT_FILE="$BATS_TEST_TMPDIR/port"
  cat > "$BATS_TEST_TMPDIR/server.py" <<'EOF'
import http.server
import sys
import urllib.parse

requests, port_file = sys.argv[1:]


class Handler(http.server.BaseHTTPRequestHandler):
    def do_GET(self):
        parts = urllib.parse.urlsplit(self.path)
        path = urllib.parse.unquote(parts.path)
        query = urllib.parse.parse_qs(parts.query)
        if path.endswith("/merge_requests"):
            with open(requests, "a") as log:
                log.write(f"branch={query['source_branch']} state={query.get('state')}{chr(10)}")
            self.send_response(200)
            self.end_headers()
            self.wfile.write(b"[]")
            return
        ref = query.get("ref", [""])[0]
        with open(requests, "a") as log:
            log.write(f"{path.split('/files/')[1]} {ref}|{chr(10)}")
        name = path.rsplit("/", 2)[1]
        body = f"{name[:-2]} <- function(x) x" if "scripts/R/" in path else "#!/usr/bin/env Rscript"
        self.send_response(200)
        self.end_headers()
        self.wfile.write(body.encode() + b"\n")

    def log_message(self, *args):
        pass


server = http.server.HTTPServer(("127.0.0.1", 0), Handler)
with open(port_file, "w") as out:
    out.write(str(server.server_port))
server.serve_forever()
EOF
  # Close bats's own descriptor 3, or bats waits for the server at the end.
  python3 "$BATS_TEST_TMPDIR/server.py" "$REQUESTS" "$PORT_FILE" 3>&- &
  SERVER_PID=$!
  for _ in $(seq 50); do
    [ -s "$PORT_FILE" ] && break
    sleep 0.1
  done
  [ -s "$PORT_FILE" ]
  mkdir -p "$BATS_TEST_TMPDIR/bin" "$BATS_TEST_TMPDIR/work"
  printf '%s\n' '#!/bin/sh' 'exit 0' > "$BATS_TEST_TMPDIR/bin/Rscript"
  chmod 700 "$BATS_TEST_TMPDIR/bin/Rscript"
  cd "$BATS_TEST_TMPDIR/work"
}

teardown() {
  [ -z "${SERVER_PID:-}" ] || kill "$SERVER_PID"
}

# run_step TEMPLATE JOB SECTION INDEX -- run one script step of a template job.
run_step() {
  ruby -ryaml -e 'puts YAML.load_file(ARGV[0]).fetch(ARGV[1]).fetch(ARGV[2])[ARGV[3].to_i]' \
    "$TEMPLATES/$1" "$2" "$3" "$4" > "$BATS_TEST_TMPDIR/step.sh"
  run env PATH="$BATS_TEST_TMPDIR/bin:$PATH" no_proxy=127.0.0.1 NO_PROXY=127.0.0.1 \
    CI_JOB_TOKEN=job GITLAB_TOKEN= GLA_AUTH_HEADER="JOB-TOKEN: job" \
    CI_API_V4_URL="http://127.0.0.1:$(cat "$PORT_FILE")/api/v4" GLA_PROJECT_ID=1 \
    CI_PROJECT_ID=2 CI_COMMIT_REF_NAME='feat+1#2&x' CI_MERGE_REQUEST_IID= \
    GLA_REF='release+1#2 &x' GLA_R_HELPERS_DIR=.gla-R bash "$BATS_TEST_TMPDIR/step.sh"
}

# Every request must have carried the ref unchanged, and FILE must be among them.
assert_ref_arrived() {
  [ "$status" -eq 0 ]
  grep -qF "$1/raw release+1#2 &x|" "$REQUESTS"
  ! grep -vF '/raw release+1#2 &x|' "$REQUESTS"
}

@test "the lint template's R helpers are fetched at the exact ref" {
  run_step lint.yml .gla-linting script 2
  assert_ref_arrived scripts/R/safe_char.R
}

@test "the lint template's lint script is fetched at the exact ref" {
  run_step lint.yml .gla-linting script 3
  assert_ref_arrived scripts/lint-codequality.R
}

@test "the review job's scripts are fetched at the exact ref" {
  run_step claude.yml .gla-claude-review before_script 1
  assert_ref_arrived scripts/claude-review.sh
}

@test "the respond job's scripts are fetched at the exact ref" {
  count=$(ruby -ryaml -e 'puts YAML.load_file(ARGV[0]).fetch(".gla-claude-respond").fetch("before_script").size' \
    "$TEMPLATES/claude.yml")
  run_step claude.yml .gla-claude-respond before_script $((count - 1))
  assert_ref_arrived scripts/claude-respond.sh
  grep -qF 'scripts/lib/logging.sh/raw ' "$REQUESTS"
}

@test "the version check asks for the merge request of the exact branch" {
  step=$(ruby -ryaml -e '
    puts YAML.load_file(ARGV[0]).fetch(".gla-version-check").fetch("script").index { |s| s.include?("source_branch=") }
  ' "$TEMPLATES/version-check.yml")
  run_step version-check.yml .gla-version-check script "$step"
  grep -qxF "branch=['feat+1#2&x'] state=['opened']" "$REQUESTS"
}

@test "no template or script pastes a ref or branch into a fetched URL" {
  run grep -rnE '^[^#]*(curl|URL=|url=|https?://|API_V4_URL).*[?&](ref|source_branch)=\$\{?[A-Z]' \
    "$TEMPLATES" "$BATS_TEST_DIRNAME/../../scripts"
  # claude-review.sh encodes its branch first, in ENCODED_BRANCH.
  output=$(grep -v '\${ENCODED_' <<< "$output" || true)
  [ -z "$output" ]
}
