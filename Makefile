# Thin wrappers so nobody has to remember backend flags.
# `make` or `make help` lists everything.

SHELL         := bash
.SHELLFLAGS   := -euo pipefail -c
.DEFAULT_GOAL := help

ENV    ?= dev
REGION ?= us-east-1
TF     ?= terraform

# Derived, never stored: the state bucket is tfstate-<account-id>-<region>.
ACCOUNT  = $(shell aws sts get-caller-identity --query Account --output text)
BUCKET   = tfstate-$(ACCOUNT)-$(REGION)
BACKEND  = -backend-config="bucket=$(BUCKET)" -backend-config="region=$(REGION)"
REGISTRY = $(ACCOUNT).dkr.ecr.$(REGION).amazonaws.com

ROOTS   := bootstrap envs/dev envs/prod
MODULES := modules/network modules/cluster modules/service
VERSION  = $(shell tr -d '[:space:]' < app/VERSION)

.PHONY: help
help: ## Show this help
	@grep -E '^[a-zA-Z_-]+:.*## ' $(MAKEFILE_LIST) | awk 'BEGIN {FS = ":.*## "} {printf "  \033[1m%-20s\033[0m %s\n", $$1, $$2}'

# ---------- local checks (no AWS credentials needed) ----------

.PHONY: fmt
fmt: ## Format every Terraform file
	$(TF) fmt -recursive

.PHONY: lock
lock: ## Create/refresh provider lock files for the roots (commit the result)
	@for d in $(ROOTS); do \
	  echo "==> $$d"; \
	  $(TF) -chdir=$$d init -backend=false -input=false -upgrade > /dev/null; \
	  test -f $$d/.terraform.lock.hcl && echo "    wrote $$d/.terraform.lock.hcl"; \
	done
	@echo "Now commit them: git add bootstrap/.terraform.lock.hcl envs/*/.terraform.lock.hcl"

.PHONY: test
test: ## Validate every root and module and run the mocked tests
	@for d in $(ROOTS) $(MODULES); do \
	  echo "==> $$d"; \
	  $(TF) -chdir=$$d init -backend=false -input=false > /dev/null; \
	  $(TF) -chdir=$$d validate; \
	  if [ -d $$d/tests ]; then $(TF) -chdir=$$d test; fi; \
	done
	@if command -v go > /dev/null; then \
	  cd app && go vet ./... && go test ./...; \
	else \
	  echo "==> app: Go is not installed; 'docker build app' runs the same vet and tests"; \
	fi

.PHONY: lint
lint: ## tflint + trivy (the same gates CI runs)
	tflint --init --config "$(CURDIR)/.tflint.hcl"
	tflint --recursive --config "$(CURDIR)/.tflint.hcl"
	trivy config --severity HIGH,CRITICAL --exit-code 1 .

.PHONY: docs
docs: ## Regenerate the inputs/outputs tables in the module READMEs
	@for m in $(MODULES); do terraform-docs $$m; done

.PHONY: check
check: ## Everything CI checks, locally
	$(TF) fmt -check -recursive -diff
	$(MAKE) test lint

# ---------- bootstrap (you, with admin credentials; never CI) ----------

.PHONY: bootstrap-create
bootstrap-create: ## Brand-new account: create the state bucket with local state, then move the state into it
	printf 'terraform {\n  backend "local" {}\n}\n' > bootstrap/backend_override.tf
	$(TF) -chdir=bootstrap init -input=false
	$(TF) -chdir=bootstrap apply
	rm bootstrap/backend_override.tf
	$(TF) -chdir=bootstrap init -input=false -migrate-state -force-copy $(BACKEND)
	@echo "State is now in the bucket under bootstrap/terraform.tfstate."
	@echo "Run 'make bootstrap-plan'. When it says 'No changes', delete bootstrap/terraform.tfstate*"

.PHONY: bootstrap-init
bootstrap-init: ## Initialise bootstrap against the existing state bucket
	$(TF) -chdir=bootstrap init -input=false $(BACKEND)

.PHONY: bootstrap-plan
bootstrap-plan: bootstrap-init ## Plan the bootstrap layer
	$(TF) -chdir=bootstrap plan

.PHONY: bootstrap-apply
bootstrap-apply: bootstrap-init ## Apply the bootstrap layer
	$(TF) -chdir=bootstrap apply

.PHONY: gh-secrets
gh-secrets: bootstrap-init ## Give GitHub the three role ARNs and switch AWS access on
	gh secret set AWS_PLAN_ROLE_ARN  --body "$$($(TF) -chdir=bootstrap output -raw plan_role_arn)"
	gh secret set AWS_APPLY_ROLE_ARN --body "$$($(TF) -chdir=bootstrap output -raw apply_role_arn)"
	gh secret set AWS_PUSH_ROLE_ARN  --body "$$($(TF) -chdir=bootstrap output -raw push_role_arn)"
	gh variable set AWS_ENABLED --body true

# ---------- environments (ENV=dev|prod) ----------

.PHONY: init
init: ## terraform init for ENV
	$(TF) -chdir=envs/$(ENV) init -input=false $(BACKEND)

.PHONY: plan
plan: init ## terraform plan for ENV
	$(TF) -chdir=envs/$(ENV) plan

.PHONY: apply
apply: init ## terraform apply for ENV (asks before changing anything)
	$(TF) -chdir=envs/$(ENV) apply

.PHONY: destroy
destroy: init ## terraform destroy for ENV (asks first)
	$(TF) -chdir=envs/$(ENV) destroy

.PHONY: output
output: init ## Show ENV's outputs (URL, services)
	$(TF) -chdir=envs/$(ENV) output

# ---------- image (the `image` workflow does this in CI) ----------

.PHONY: image
image: ## Build, test and push app/ as <registry>/platform-stack/hbsvc:<app/VERSION>
	docker build --build-arg VERSION=$(VERSION) -t hbsvc:$(VERSION) app
	aws ecr get-login-password --region $(REGION) | docker login --username AWS --password-stdin $(REGISTRY)
	docker tag hbsvc:$(VERSION) $(REGISTRY)/platform-stack/hbsvc:$(VERSION)
	docker push $(REGISTRY)/platform-stack/hbsvc:$(VERSION)
	docker logout $(REGISTRY)
