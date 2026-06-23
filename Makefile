.PHONY: up down reset grade new-lab seed verify labs

CERT ?= cka
ID ?=
ENDPOINT ?= http://127.0.0.1:30080

up:
	docker compose up --build

down:
	docker compose down

reset:
	./scripts/reset.sh

grade:
	./scripts/grade.sh

new-lab:
	./scripts/new-lab.sh "$(CERT)" "$(ID)"

# ── Phase 2: Lab runner ─────────────────────────────────────────────

labs:
	@curl -fsS "$(ENDPOINT)/api/labs" | python3 -m json.tool

seed:
	@test -n "$(ID)" || { echo "Usage: make seed CERT=cka ID=svc-selector" >&2; exit 2; }
	curl -fsS -X POST "$(ENDPOINT)/api/labs/$(CERT)/$(ID)/setup" | python3 -m json.tool

verify:
	@test -n "$(ID)" || { echo "Usage: make verify CERT=cka ID=svc-selector" >&2; exit 2; }
	curl -fsS -X POST "$(ENDPOINT)/api/labs/$(CERT)/$(ID)/verify" | python3 -m json.tool
