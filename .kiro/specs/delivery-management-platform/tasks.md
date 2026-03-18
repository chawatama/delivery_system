# Implementation Plan: Delivery Management Platform

## Overview

Incremental implementation of the cloud-native delivery management platform. Tasks are ordered so each step builds on the previous: infrastructure first, then backend Lambda functions, then frontend apps, then cross-cutting concerns (security, reporting, CI/CD). All backend code is Python 3.12; all frontend code is React (TypeScript). Property-based tests use Hypothesis.

## Tasks

- [x] 1. Repository structure and project scaffolding
  - Create monorepo layout: `terraform/`, `backend/lambdas/`, `backend/layers/`, `frontend/driver-app/`, `frontend/provider-app/`, `frontend/admin-app/`, `tests/`
  - Add root `pyproject.toml` / `requirements-dev.txt` with shared dev dependencies (pytest, hypothesis, black, ruff, moto)
  - Add `.gitignore`, `README.md`, and `Makefile` with targets: `lint`, `test`, `tf-plan`, `tf-apply`
  - _Requirements: 20.1, 20.2_


- [x] 2. Terraform core infrastructure — state backend and shared modules
  - Create `terraform/backend.tf` with S3 backend and DynamoDB state-lock table
  - Create `terraform/main.tf` with workspace-aware locals (`staging` / `production`) and resource name suffix `${terraform.workspace}`
  - Create `terraform/variables.tf` and `terraform/outputs.tf`
  - Create `terraform/environments/staging.tfvars` and `production.tfvars`
  - _Requirements: 20.1, 20.2, 20.3, 20.4_

- [x] 3. Terraform module — DynamoDB tables
  - Create `terraform/modules/dynamodb/main.tf` provisioning `delivery-platform-{env}` (main table) with on-demand billing, SSE, and all GSIs (GSI1–GSI3) as defined in design Section 5.1
  - Add `delivery-platform-audit-{env}` table with on-demand billing, SSE, and no TTL
  - Export table ARNs and stream ARNs as module outputs
  - _Requirements: 19.2, 20.1, 21.2, 17.3_

- [x] 4. Terraform module — S3 buckets
  - Create `terraform/modules/s3/main.tf` provisioning `delivery-platform-documents-{env}`, `delivery-platform-reports-{env}`, and `delivery-platform-frontend-{env}`
  - Apply SSE-KMS, block all public access, and lifecycle rule (7-day expiry) on reports bucket
  - _Requirements: 1.5, 8.3, 20.1, 21.2_

- [x] 5. Terraform module — Cognito user pool
  - Create `terraform/modules/cognito/main.tf` with one user pool, three groups (`drivers`, `service_providers`, `admins`), custom attributes (`profile_status`, `zone_id`), and advanced security mode enabled
  - Define app client with OAuth 2.0 flows; wire pre-token-generation Lambda trigger placeholder
  - _Requirements: 21.5, 15.2, 12.1_

- [x] 6. Terraform module — IAM roles and policies
  - Create `terraform/modules/iam/main.tf` with a dedicated IAM role per Lambda function
  - Scope each role to least-privilege permissions as defined in design Section 12 (e.g., `audit-writer` gets only `PutItem` on audit table; `notification-handler` gets `sns:Publish` + `secretsmanager:GetSecretValue` on specific ARNs)
  - Add explicit `Deny` for `DeleteItem` on the audit table for all roles
  - _Requirements: 21.3, 17.4_


- [x] 7. Terraform module — Lambda functions and layers
  - Create `terraform/modules/lambda/main.tf` defining all 11 Lambda functions (design Section 6) with Python 3.12 runtime, reserved concurrency, environment variables, and attached IAM roles
  - Create a shared Lambda layer (`backend/layers/common/`) containing `boto3`, `bcrypt`, `ulid-py`, `requests`, and `msal` (Microsoft Graph auth)
  - Wire EventBridge and SQS triggers to the appropriate functions
  - _Requirements: 19.1, 20.1_

- [x] 8. Terraform module — API Gateway
  - Create `terraform/modules/api_gateway/main.tf` with a regional REST API, Cognito authorizer, and all routes from design Section 8 (`/auth/*`, `/v1/drivers/*`, `/v1/providers/*`, `/v1/orders/*`, `/v1/admin/*`)
  - Add `staging` and `production` stages with stage variables
  - Create usage plans and API keys per Service_Provider (configurable count); attach rate-limiting throttle settings
  - _Requirements: 15.1, 15.4, 15.5, 3.3_

- [x] 9. Terraform module — EventBridge, SQS, and SNS
  - Create `terraform/modules/eventbridge/main.tf` with custom bus `delivery-platform-bus-{env}` and rules routing `order.created` → dispatch Lambda, `order.in_transit` → notification Lambda, all domain events → audit-writer Lambda
  - Create `terraform/modules/sqs/main.tf` with notification queue + DLQ; set visibility timeout and max receive count (3)
  - Create `terraform/modules/sns/main.tf` for SMS topics
  - _Requirements: 5.1, 9.2, 19.4_

- [x] 10. Terraform module — Secrets Manager, CloudFront, and CloudWatch
  - Create `terraform/modules/secrets_manager/main.tf` with secret resources for `graph-api-credentials`, `whatsapp-credentials`, and `payment-gateway-credentials` (values injected via CI, not hardcoded)
  - Create `terraform/modules/cloudfront/main.tf` with OAC distribution pointing to the frontend S3 bucket
  - Create `terraform/modules/cloudwatch/main.tf` with log groups per Lambda, DLQ alarm, and error-rate alarm
  - _Requirements: 21.7, 20.1, 19.4_

- [x] 11. Checkpoint — Terraform plan passes cleanly
  - Run `terraform init` and `terraform plan -var-file=environments/staging.tfvars` with no errors
  - Ensure all module outputs are wired into root `outputs.tf`
  - Ensure all tests pass, ask the user if questions arise.


- [x] 12. Backend shared utilities layer
  - Implement `backend/layers/common/utils/response.py` — standard Lambda response builder (status code, CORS headers, JSON body)
  - Implement `backend/layers/common/utils/auth.py` — JWT claim extractor (group, sub, custom attributes) from API Gateway event
  - Implement `backend/layers/common/utils/validation.py` — input sanitisation helpers (string length, regex, allowed values) to prevent injection
  - Implement `backend/layers/common/utils/dynamodb.py` — DynamoDB client singleton with retry logic
  - Implement `backend/layers/common/utils/secrets.py` — Secrets Manager client with module-level cache (60-second TTL)
  - _Requirements: 21.4, 21.3_

- [x] 13. `cognito-trigger` Lambda — pre-token-generation and account lockout
  - Implement `backend/lambdas/cognito_trigger/handler.py` injecting `cognito:groups`, `profile_status`, and `zone_id` custom claims into the JWT at pre-token-generation
  - Implement failed-login counter: increment `failed_attempts` in DynamoDB on `USER_MIGRATION` / auth failure events; after 5 failures set Cognito user status to `FORCE_CHANGE_PASSWORD` and emit `account.locked` to EventBridge
  - _Requirements: 21.5, 15.2_

- [ ] 14. `auth-handler` Lambda — registration, verification, login, refresh
  - Implement `POST /auth/register` for both Driver and Service_Provider: validate inputs, create Cognito user in the correct group, write initial Profile item to DynamoDB with status `pending_verification`, emit `user.registered` event to EventBridge
  - Implement `POST /auth/verify-email`: exchange verification token, update Profile status to `pending_approval`, emit `user.email_verified`
  - Implement `POST /auth/login`: call Cognito `InitiateAuth`, return access + refresh tokens
  - Implement `POST /auth/refresh`: call Cognito `InitiateAuth` with `REFRESH_TOKEN_AUTH` flow
  - _Requirements: 1.1, 1.2, 2.1, 21.6_

  - [ ]* 14.1 Write unit tests for auth handler input validation
    - Test registration with missing fields, invalid email format, weak password
    - Test verify-email with expired/invalid token
    - _Requirements: 1.1, 2.1, 21.4_


- [ ] 15. `driver-handler` Lambda — profile CRUD, document upload, zone selection
  - Implement `GET /v1/drivers/me` and `PUT /v1/drivers/me`: read/update Driver Profile in DynamoDB; validate JWT group == `drivers`
  - Implement `POST /v1/drivers/me/documents`: generate S3 pre-signed PUT URL (15-minute expiry, scoped to `documents/drivers/{driver_id}/`); validate file extension and size metadata; record S3 key in DynamoDB
  - Implement `PUT /v1/drivers/me/zone`: enforce 24-hour lock (compare `zone_changed_at` timestamp); reject with time-remaining if within window; update `ZONE_SELECTION` item and emit `driver.zone_changed` to EventBridge; write Audit_Log entry
  - _Requirements: 1.3, 1.4, 1.5, 3.1, 3.2, 3.3, 3.4, 3.6_

  - [ ]* 15.1 Write unit tests for zone selection 24-hour lock enforcement
    - Test rejection when < 24 h elapsed; test acceptance when >= 24 h elapsed; test time-remaining calculation
    - _Requirements: 3.3, 3.4_

- [ ] 16. `provider-handler` Lambda — profile CRUD, document upload, credit purchase
  - Implement `GET /v1/providers/me` and `PUT /v1/providers/me`: read/update SP Profile; validate JWT group == `service_providers`
  - Implement `POST /v1/providers/me/documents`: pre-signed PUT URL for `documents/providers/{sp_id}/`; record S3 key in DynamoDB
  - Implement `GET /v1/providers/me/credits`: return current credit balance from DynamoDB
  - Implement `POST /v1/providers/me/credits/purchase`: validate SP status == `approved`; call payment gateway; on webhook `payment.success` use `TransactWriteItems` to increment balance, write `CREDIT_TX` record, and write Audit_Log entry
  - _Requirements: 2.1, 2.2, 2.3, 2.6, 10.1, 10.2, 10.3, 10.4_

  - [ ]* 16.1 Write unit tests for credit purchase flow
    - Test failed payment leaves balance unchanged; test successful payment increments balance atomically
    - _Requirements: 10.2, 10.3_


- [ ] 17. `order-handler` Lambda — order creation and state machine
  - Implement `POST /v1/orders`: validate SP status == `approved`; calculate `credit_cost`, `commission_amount` (`floor(cost * rate / 100)`), and `driver_earnings`; display breakdown; use `TransactWriteItems` to decrement SP balance (conditional `balance >= credit_cost`), write ORDER item (status `pending`), write `CREDIT_TX` debit record, and write Audit_Log entry; emit `order.created` to EventBridge
  - Implement `GET /v1/orders/{order_id}`: return Order detail; enforce role-based visibility (Driver sees own orders, SP sees own orders, Admin sees all)
  - Implement `POST /v1/orders/{order_id}/accept`: validate Order status == `pending` and Driver has no active order (unless multi-order enabled); transition to `accepted`; emit `order.accepted`; write Audit_Log entry
  - Implement `POST /v1/orders/{order_id}/collect`: validate QR/collection-reference code; transition to `in_transit`; emit `order.in_transit`; write Audit_Log entry
  - Implement `POST /v1/orders/{order_id}/cancel`: validate SP ownership and status in (`pending`, `accepted`); refund credits via `TransactWriteItems`; transition to `cancelled`; emit `order.cancelled`; write Audit_Log entry
  - _Requirements: 4.1, 4.2, 4.3, 4.4, 4.5, 4.6, 5.2, 5.4, 5.5, 6.1, 6.2, 11.1, 11.4_

  - [ ]* 17.1 Write unit tests for order state machine transitions
    - Test all valid transitions; test all invalid transitions return 409; test terminal state immutability
    - _Requirements: 4.5, 4.6_

  - [ ]* 17.2 Write property test for order state machine invariants (Property 2)
    - **Property 2: Order state machine invariants — only defined edges are traversable; terminal states are absorbing; timestamp ordering holds**
    - **Validates: Requirements 4.5, 4.6, 18.1**


- [ ] 18. PIN generation, hashing, validation, and delivery confirmation
  - Implement `backend/lambdas/order_handler/pin.py`: `generate_pin()` → `secrets.randbelow` 6-digit string; `hash_pin(pin)` → bcrypt with cost factor 12; `validate_pin(pin, stored_hash)` → bcrypt check; `invalidate_pin(order_id)` → delete PIN item from DynamoDB
  - Implement `POST /v1/orders/{order_id}/deliver` in order-handler: require at least one photo upload (pre-signed PUT URL flow); validate PIN (max 3 attempts tracked in DynamoDB); on success use `TransactWriteItems` to set status `delivered`, record delivery timestamp, invalidate PIN, and write Audit_Log entry; emit `order.delivered`; on 3rd failure transition to `disputed`, emit `order.disputed`, notify Admin
  - _Requirements: 8.1, 8.2, 8.3, 8.4, 8.5, 8.6, 8.7, 8.8, 9.1, 9.3, 9.4, 9.5, 21.6_

  - [ ]* 18.1 Write property test for PIN round-trip (Property 3)
    - **Property 3: For any generated 6-digit PIN p: validate(p, hash(p)) == True; for any s != p: validate(s, hash(p)) == False; after delivered/disputed: validate returns False**
    - **Validates: Requirements 8.4, 9.3, 9.4**

- [ ] 19. `notification-handler` Lambda — email, SMS, WhatsApp routing
  - Implement `backend/lambdas/notification_handler/handler.py` consuming EventBridge / SQS events; route by `channel` field: `email` → Microsoft Graph API, `sms` → AWS SNS `publish`, `whatsapp` → Twilio REST API
  - Implement `backend/lambdas/notification_handler/graph_client.py`: fetch `graph-api-credentials` from Secrets Manager (cached); obtain OAuth2 `client_credentials` token via MSAL; call `POST /v1.0/me/sendMail`
  - Implement `backend/lambdas/notification_handler/whatsapp_client.py`: fetch `whatsapp-credentials` from Secrets Manager (cached); call Twilio Messages API
  - Implement retry logic: SQS visibility timeout + DLQ after 3 attempts; CloudWatch alarm on DLQ depth > 0
  - Send PIN notification when `order.in_transit` event received; send dispatch alert (SMS) to eligible Drivers when `order.created` event received
  - _Requirements: 1.2, 1.6, 1.7, 2.4, 2.5, 5.1, 6.3, 9.2, 21.5, 21.7_

  - [ ]* 19.1 Write unit tests for notification channel routing
    - Mock Graph API, SNS, and Twilio; assert correct client called per channel; assert credentials fetched from Secrets Manager not hardcoded
    - _Requirements: 9.2, 21.7_

  - [ ]* 19.2 Write property test for notification serialisation round-trip (Property 6)
    - **Property 6: deserialise(serialise(notification)) == notification for all valid notification payloads**
    - **Validates: Requirements 9.2_**


- [ ] 20. `dispatch-handler` Lambda — fan-out driver alerts
  - Implement `backend/lambdas/dispatch_handler/handler.py` triggered by `order.created` EventBridge event
  - Query GSI2 (`ZONE#<zone_id>`) to retrieve all approved Drivers in the Order's zone
  - For each eligible Driver, enqueue an SQS message to the notification queue (SMS alert)
  - Implement re-broadcast: if no `order.accepted` event received within `dispatch_timeout_seconds` (read from CONFIG item), re-query and re-enqueue
  - _Requirements: 5.1, 5.2, 5.3_

  - [ ]* 20.1 Write property test for zone dispatch invariant (Property 7)
    - **Property 7: For any Order in Zone Z, alerted Drivers == approved Drivers with active zone == Z; no Driver outside Zone Z is alerted**
    - **Validates: Requirements 5.1, 3.5**

- [ ] 21. `wallet-handler` Lambda — driver earnings on delivery
  - Implement `backend/lambdas/wallet_handler/handler.py` triggered by `order.delivered` EventBridge event
  - Use `TransactWriteItems`: increment Driver wallet balance by `driver_earnings`, write `WALLET#<order_id>` item, update ORDER status to `delivered`, write Audit_Log entry
  - _Requirements: 11.2, 12.4_

- [ ] 22. `audit-writer` Lambda — immutable audit log
  - Implement `backend/lambdas/audit_writer/handler.py` triggered by all domain EventBridge events
  - Write to `delivery-platform-audit-{env}` table: `PK=AUDIT#<entity_id>`, `SK=<ISO_timestamp>#<ulid>`, with `event_type`, `actor_id`, `previous_state`, `new_state`, `metadata`
  - Lambda IAM role has only `PutItem` on audit table — no `UpdateItem`, `DeleteItem`
  - _Requirements: 17.1, 17.2, 17.3, 17.4_

  - [ ]* 22.1 Write property test for audit log completeness (Property 4)
    - **Property 4: For N state-changing operations on an entity, Audit_Log contains exactly N entries; entries are append-only**
    - **Validates: Requirements 17.1, 17.4**

- [ ] 23. Checkpoint — backend Lambda unit tests pass
  - Run `pytest tests/unit/ --tb=short` with no failures
  - Ensure all tests pass, ask the user if questions arise.


- [ ] 24. `admin-handler` Lambda — user management, config, metrics, audit query
  - Implement `GET /v1/admin/users` and `PUT /v1/admin/users/{user_id}/status`: list all Profiles via GSI1; update status and emit appropriate event; write Audit_Log entry
  - Implement `GET /v1/admin/orders`: query all Orders with optional filters (zone, status, date range) via GSI3
  - Implement `GET /v1/admin/audit`: query audit table by `entity_id`, `event_type`, `actor_id`, or date range
  - Implement `PUT /v1/admin/config`: update `CONFIG#SYSTEM` item; record previous value, new value, and Admin identity in Audit_Log; invalidate in-memory config cache
  - Implement `GET /v1/admin/metrics`: aggregate active orders (GSI3), registered drivers/SPs (GSI1), revenue (pre-aggregated), error rate (CloudWatch SDK)
  - _Requirements: 14.1, 14.2, 14.3, 14.4, 14.5, 14.8, 17.5_

  - [ ]* 24.1 Write unit tests for admin config update
    - Test that commission rate change is recorded in Audit_Log with previous and new values; test that cache is invalidated
    - _Requirements: 14.5, 11.3_

- [ ] 25. `report-generator` Lambda — CSV and PDF generation
  - Implement `backend/lambdas/report_generator/handler.py` triggered by API Gateway (async invoke) or EventBridge schedule
  - Query DynamoDB for Orders/Credits/Wallet entries in the requested date range and entity scope
  - Generate CSV using Python `csv` module; generate PDF using `reportlab` or `weasyprint` (added to Lambda layer)
  - Upload output to `delivery-platform-reports-{env}/reports/{scope}/{entity_id}/{report_id}.{ext}`
  - Return pre-signed GET URL (15-minute expiry) in the API response
  - _Requirements: 12.3, 13.2, 14.6, 14.7_

  - [ ]* 25.1 Write property test for report idempotence (Property 8)
    - **Property 8: generate_report(params) == generate_report(params) for any fixed dataset and date range**
    - **Validates: Requirements 12.3, 13.2**


- [ ] 26. Credit balance and financial transaction property tests
  - [ ] 26.1 Implement `tests/property/test_credit_balance.py` using Hypothesis
    - [ ]* 26.1a Write property test for credit balance non-negativity (Property 1)
      - **Property 1: After any sequence of purchases and deductions, SP credit balance >= 0**
      - **Validates: Requirements 4.3, 4.4, 10.2**
    - [ ]* 26.1b Write property test for credit balance arithmetic (Property 1 — arithmetic)
      - **Property 1: balance_after == balance_before + purchase - deduction for every atomic transaction**
      - **Validates: Requirements 10.2, 11.1**
    - [ ]* 26.1c Write property test for concurrent deduction safety (Property 10)
      - **Property 10: Given N concurrent order confirmations with total cost > balance, only the subset fitting within balance succeeds; final balance >= 0**
      - **Validates: Requirements 4.3, 4.4**
  - _Requirements: 4.3, 4.4, 10.2, 11.1_

- [ ] 27. Commission calculation property tests
  - [ ]* 27.1 Write property test for commission invariant (Property 5)
    - **Property 5: driver_earnings + commission_amount == total_credit_cost; commission_amount == floor(cost * rate / 100); rate changes do not affect existing orders**
    - **Validates: Requirements 11.1, 11.4**

- [ ] 28. Pre-signed URL expiry property tests
  - [ ]* 28.1 Write property test for pre-signed URL expiry (Property 9)
    - **Property 9: URL valid at T+14m, invalid at T+16m; URLs for different keys are distinct**
    - **Validates: Requirements 1.5, 8.3**

- [ ] 29. Checkpoint — all property-based tests pass
  - Run `pytest tests/property/ --tb=short` with no failures
  - Ensure all tests pass, ask the user if questions arise.


- [ ] 30. React shared component library
  - Create `frontend/shared/` with reusable components: `Button`, `Input`, `Modal`, `Table`, `StatusBadge`, `LoadingSpinner`, `ErrorBoundary`
  - Implement shared Cognito auth hook (`useAuth`) handling login, logout, token refresh, and post-login redirect
  - Implement shared API client (`apiClient.ts`) attaching `Authorization: Bearer <token>` to all requests; handle 401 by redirecting to login with destination URL preserved
  - _Requirements: 16.1, 16.3, 16.4_

- [ ] 31. React driver app (`frontend/driver-app`)
  - Scaffold CRA/Vite React TypeScript app; configure responsive CSS baseline (320px–2560px, no horizontal scroll)
  - Implement screens: Login, Registration, Email Verification, Zone Selection, Order List (incoming alerts), Order Detail (accept / collect / deliver), Delivery Confirmation (photo upload + PIN entry), Earnings / Wallet, Report Download
  - Wire zone selection to `PUT /v1/drivers/me/zone`; display time-remaining error when 24-hour lock is active
  - Wire delivery confirmation: upload photo via pre-signed URL, then `POST /v1/orders/{id}/deliver` with PIN
  - _Requirements: 3.1, 3.4, 6.1, 7.1, 7.2, 8.1, 8.6, 12.1, 12.2, 16.1, 16.2, 16.3, 16.4_

- [ ] 32. React provider app (`frontend/provider-app`)
  - Scaffold Vite React TypeScript app; responsive baseline
  - Implement screens: Login, Registration, Email Verification, Dashboard (credit balance, order summary), Order Creation (recipient details, channel selection, cost breakdown preview), Order Tracking, Credit Purchase, Report Download
  - Wire order creation to `POST /v1/orders`; display `credit_cost`, `commission_amount`, `driver_earnings` before confirmation
  - Display credit shortfall error when balance insufficient
  - _Requirements: 4.1, 4.2, 4.4, 10.1, 13.1, 16.1, 16.2, 16.3, 16.4_


- [ ] 33. React admin dashboard (`frontend/admin-app`)
  - Scaffold Vite React TypeScript app; responsive baseline
  - Implement screens: Login, Dashboard Home (metrics panel polling `/v1/admin/metrics` every 30 s), User Management (list, approve/reject/suspend), Order Management (list with filters, audit log view), Configuration (commission rate, dispatch timeout, zone definitions, credit exchange rate, PIN retry limit, deprecation period), Report Generation
  - Restrict all routes to `admins` group; redirect unauthenticated users to login
  - _Requirements: 14.1, 14.2, 14.3, 14.4, 14.5, 14.6, 14.7, 14.8_

- [ ] 34. Security hardening — input validation, bcrypt, KMS, rate limiting
  - Add request body JSON schema validation in each Lambda handler using `jsonschema`; return HTTP 400 with field-level error messages on validation failure
  - Confirm bcrypt cost factor 12 is applied in `pin.py` and any password-handling code (Cognito handles user passwords; bcrypt applies to PIN hashing)
  - Upgrade DynamoDB SSE to CMK (KMS) in Terraform for production workspace via `server_side_encryption` block with `kms_master_key_id`
  - Verify API Gateway usage plan throttle settings are applied per SP; add WAF WebACL to API Gateway for SQL injection and XSS managed rules
  - _Requirements: 21.1, 21.2, 21.3, 21.4, 21.6, 15.4_

- [ ] 35. API documentation
  - Create `docs/openapi.yaml` (OpenAPI 3.0) covering all routes from design Section 8 with request/response schemas, auth requirements, and error codes
  - Configure API Gateway to serve the spec at a public URL (e.g., via a `/docs` route returning the YAML or via API Gateway developer portal)
  - _Requirements: 15.6_


- [ ] 36. CI/CD pipeline
  - Create `.github/workflows/ci.yml` (or equivalent): lint (ruff, eslint), unit tests (`pytest tests/unit/`), property tests (`pytest tests/property/`), Terraform validate and plan against staging
  - Create `.github/workflows/deploy-staging.yml`: on merge to `main`, run `terraform apply` for staging workspace, package and deploy all Lambda functions, build and sync frontend apps to S3, invalidate CloudFront cache
  - Create `.github/workflows/deploy-production.yml`: manual trigger with approval gate; same steps targeting production workspace
  - Inject Secrets Manager secret values via CI environment variables (never committed to repo)
  - _Requirements: 20.2, 20.3, 21.7_

- [ ] 37. Staging environment deployment and smoke tests
  - Apply Terraform to staging workspace; verify all resources created without errors
  - Implement `tests/smoke/test_staging.py`: register a Driver, verify email, approve via admin API, create an SP, purchase credits, create an order, accept, collect, deliver (with mock PIN), assert final status == `delivered` and Driver wallet updated
  - _Requirements: 19.5, 20.3_

- [ ] 38. Production environment deployment
  - Apply Terraform to production workspace with `production.tfvars`
  - Verify CloudFront distributions, API Gateway stages, and all Lambda functions are live
  - Confirm Secrets Manager secrets are populated with production credentials
  - _Requirements: 20.2, 20.3_

- [ ] 39. Final checkpoint — full test suite passes
  - Run `pytest tests/ --tb=short` (unit + property + smoke) with no failures
  - Verify Lighthouse mobile score >= 80 on driver-app and provider-app primary views
  - Ensure all tests pass, ask the user if questions arise.

## Notes

- Tasks marked with `*` are optional and can be skipped for a faster MVP
- Each task references specific requirements for traceability
- Checkpoints (tasks 11, 23, 29, 39) ensure incremental validation at natural boundaries
- Property tests (Hypothesis) cover all 10 correctness properties from design Section 14
- All financial mutations use DynamoDB `TransactWriteItems` — never plain `UpdateItem`
- Secrets Manager credentials are never hardcoded; always injected at runtime or via CI
