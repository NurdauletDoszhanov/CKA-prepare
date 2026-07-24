.PHONY: up down reset grade new-lab seed verify labs logs status package smoke help

CERT ?= cka
ID ?=
CONTEXT ?= cluster-1
ENDPOINT ?= http://127.0.0.1:30080
IMAGE_TAG ?= latest

help:
	@echo "Kubernetes Exam Simulator"
	@echo ""
	@echo "Stack:"
	@echo "  make up                 Build and start the local stack"
	@echo "  make down               Stop and remove the local stack"
	@echo "  make status             Show cluster/app status"
	@echo "  make logs               Tail recent facilitator logs"
	@echo "  make reset              Recreate the disposable K3D cluster"
	@echo ""
	@echo "Labs:"
	@echo "  make labs               List available labs"
	@echo "  make seed ID=svc-selector CERT=cka"
	@echo "  make verify ID=svc-selector CERT=cka"
	@echo "  make grade              Run overall grading"
	@echo "  make new-lab CERT=cka ID=my-lab [CONTEXT=cluster-1]"
	@echo ""
	@echo "Packaging:"
	@echo "  make package            Build local images tagged :$(IMAGE_TAG)"
	@echo "  make smoke              Run end-to-end smoke test (stack must be up)"

up:
	docker compose up --build

down:
	docker compose down

status:
	@curl -fsS "$(ENDPOINT)/api/status" | python3 -m json.tool

logs:
	@curl -fsS "$(ENDPOINT)/api/logs" | python3 -m json.tool

reset:
	./scripts/reset.sh

grade:
	./scripts/grade.sh

new-lab:
	./scripts/new-lab.sh "$(CERT)" "$(ID)" "$(CONTEXT)"

labs:
	@curl -fsS "$(ENDPOINT)/api/labs" | python3 -m json.tool

seed:
	@test -n "$(ID)" || { echo "Usage: make seed CERT=cka ID=svc-selector" >&2; exit 2; }
	curl -fsS -X POST "$(ENDPOINT)/api/labs/$(CERT)/$(ID)/setup" | python3 -m json.tool

verify:
	@test -n "$(ID)" || { echo "Usage: make verify CERT=cka ID=svc-selector" >&2; exit 2; }
	curl -fsS -X POST "$(ENDPOINT)/api/labs/$(CERT)/$(ID)/verify" | python3 -m json.tool

package:
	docker compose build
	@echo "Images built with compose project tags (see docker-compose.yaml)."

smoke:
	chmod +x ./scripts/smoke-test.sh
	./scripts/smoke-test.sh
