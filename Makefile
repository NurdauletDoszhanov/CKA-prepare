.PHONY: up down reset grade new-lab

CERT ?= cka
ID ?=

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
