# Delivery Management Platform

A cloud-native delivery management platform built on AWS, connecting service providers, drivers, and recipients through a real-time order lifecycle. The platform handles order creation, driver dispatch, PIN-based delivery confirmation, and multi-channel notifications (email, SMS, WhatsApp).

## Prerequisites

- Python 3.12+
- Node 18+
- Terraform 1.5+
- AWS CLI configured

## Project Structure

```
delivery-management-platform/
├── terraform/              # Infrastructure as Code (Terraform modules + environments)
├── backend/
│   ├── lambdas/            # Python 3.12 Lambda function handlers
│   └── layers/common/      # Shared Lambda layer (utilities, clients)
├── frontend/
│   ├── driver-app/         # React app for drivers
│   ├── provider-app/       # React app for service providers
│   └── admin-app/          # React admin dashboard
├── tests/
│   ├── unit/               # Unit tests (pytest)
│   ├── property/           # Property-based tests (Hypothesis)
│   └── smoke/              # End-to-end smoke tests against staging
└── docs/                   # OpenAPI spec and additional documentation
```

## Getting Started

### Backend

```bash
# Install dev dependencies
make install-dev

# Run linting
make lint

# Run unit tests
make test
```

### Frontend

```bash
# Driver app
cd frontend/driver-app
npm install
npm run dev

# Provider app
cd frontend/provider-app
npm install
npm run dev

# Admin app
cd frontend/admin-app
npm install
npm run dev
```

### Terraform

```bash
# Initialise Terraform
make tf-init

# Plan against staging
make tf-plan

# Apply to staging
make tf-apply
```

## Running Tests

```bash
# Unit tests only
make test

# Property-based tests only
make test-property

# Full test suite
make test-all
```

## Deployment

Deployments are managed via Terraform workspaces (`staging` and `production`). See `.github/workflows/` for CI/CD pipeline definitions.

```bash
# Staging
terraform workspace select staging
make tf-apply

# Production (requires manual approval in CI)
terraform workspace select production
make tf-plan-prod
```
