.PHONY: lint format test test-property test-all tf-init tf-plan tf-apply tf-plan-prod install-dev

lint:
	ruff check backend/ tests/
	black --check backend/ tests/

format:
	ruff check --fix backend/ tests/
	black backend/ tests/

test:
	pytest tests/unit/ --tb=short

test-property:
	pytest tests/property/ --tb=short

test-all:
	pytest tests/ --tb=short

tf-init:
	terraform -chdir=terraform init

tf-plan:
	terraform -chdir=terraform plan -var-file=environments/staging.tfvars

tf-apply:
	terraform -chdir=terraform apply -var-file=environments/staging.tfvars

tf-plan-prod:
	terraform -chdir=terraform plan -var-file=environments/production.tfvars

install-dev:
	pip install -r requirements-dev.txt
