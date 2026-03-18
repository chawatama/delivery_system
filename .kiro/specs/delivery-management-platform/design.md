# Technical Design Document

## Delivery Management Platform

---

## 1. High-Level Architecture

```
┌─────────────────────────────────────────────────────────────────────┐
│                          Clients                                     │
│  ┌──────────────┐  ┌──────────────┐  ┌──────────────────────────┐  │
│  │ Driver Web   │  │ SP Web App   │  │ Admin Dashboard (React)  │  │
│  │ App (React)  │  │   (React)    │  │                          │  │
│  └──────┬───────┘  └──────┬───────┘  └────────────┬─────────────┘  │
│         │                 │                        │                 │
│         └─────────────────┴────────────────────────┘                │
│                           │ HTTPS / JWT                              │
└───────────────────────────┼─────────────────────────────────────────┘
                            │
                ┌───────────▼────────────┐
                │   AWS API Gateway      │
                │   REST (versioned)     │
                │   /v1/...  /v2/...     │
                │   Cognito Authorizer   │
                └───────────┬────────────┘
                            │ Lambda Proxy
          ┌─────────────────┼──────────────────────┐
          │                 │                       │
   ┌──────▼──────┐  ┌───────▼──────┐  ┌────────────▼──────┐
   │  Auth       │  │  Order       │  │  Admin            │
   │  Lambda     │  │  Lambda      │  │  Lambda           │
   └──────┬──────┘  └───────┬──────┘  └────────────┬──────┘
          │                 │                       │
          └─────────────────┼───────────────────────┘
                            │
          ┌─────────────────┼──────────────────────────────┐
          │                 │                              │
   ┌──────▼──────┐  ┌───────▼──────┐  ┌───────────────────▼──┐
   │  DynamoDB   │  │     S3       │  │  AWS Secrets Manager  │
   │  (tables)   │  │  (docs/      │  │  (Graph API creds,    │
   │             │  │   photos)    │  │   API keys, etc.)     │
   └─────────────┘  └─────────────┘  └──────────────────────┘
          │
   ┌──────▼──────────────────────────────────────────────────┐
   │                  Event Bus (EventBridge)                 │
   │  order.created → Dispatch Lambda                        │
   │  order.in_transit → Notification Lambda                 │
   └──────┬──────────────────────────────────────────────────┘
          │
   ┌──────▼──────────────────────────────────────────────────┐
   │              Notification Lambda                         │
   │  Email  → Microsoft Graph API (via Secrets Manager)     │
   │  SMS    → AWS SNS                                        │
   │  WA     → Twilio / WhatsApp Business API                │
   └─────────────────────────────────────────────────────────┘
```

---

## 2. Tech Stack Summary

| Layer            | Technology                                      |
|------------------|-------------------------------------------------|
| Frontend         | React (mobile-adaptive, responsive 320–2560px)  |
| Auth             | AWS Cognito (user pools) + JWT                  |
| API              | AWS API Gateway REST (versioned: /v1, /v2)      |
| Backend compute  | Python 3.12 on AWS Lambda                       |
| Database         | DynamoDB (on-demand capacity)                   |
| Object storage   | S3                                              |
| Email            | Microsoft Graph API (Azure AD app registration) |
| SMS              | AWS SNS                                         |
| WhatsApp         | Twilio or WhatsApp Business API (flexible)      |
| Event bus        | AWS EventBridge                                 |
| Secrets          | AWS Secrets Manager                             |
| IaC              | Terraform (staging + production workspaces)     |
| Real-time events | EventBridge rules + SQS queues                  |

---

## 3. Component Breakdown

### 3.1 Frontend (React)

Three single-page applications sharing a component library, served from S3 + CloudFront:

- `driver-app` — zone selection, order acceptance, collection/delivery confirmation, earnings
- `provider-app` — order creation, credit purchase, delivery tracking, reports
- `admin-app` — dashboard, user management, configuration, reports

All apps authenticate via AWS Cognito hosted UI or custom Cognito SDK integration. JWT access tokens are attached to every API Gateway request.

### 3.2 AWS Cognito

- One User Pool with three groups: `drivers`, `service_providers`, `admins`
- Custom attributes: `profile_status`, `zone_id`
- Pre-token-generation Lambda trigger injects group claims into JWT
- Account lockout: Cognito advanced security + custom Lambda trigger for 5-attempt lockout

### 3.3 API Gateway

- REST API, regional endpoint
- Base path: `https://api.{domain}/v1/`
- Cognito authorizer on all routes except `/auth/*`
- Usage plans per Service_Provider for rate limiting
- API keys issued per Service_Provider for programmatic access
- Stages: `staging`, `production`

### 3.4 Lambda Functions (see Section 6 for full inventory)

All functions written in Python 3.12, packaged with dependencies via Lambda layers. Each function has a dedicated IAM role with least-privilege permissions.

### 3.5 DynamoDB

Single-table design with entity-type prefixes on partition keys. See Section 5 for full table schemas.

### 3.6 S3

Two buckets per environment. See Section 7 for structure.

### 3.7 EventBridge

Custom event bus `delivery-platform-bus`. Rules route domain events to target Lambda functions or SQS queues.

### 3.8 Notification Service

Dedicated `notification-lambda` consumes events from EventBridge. Routes to:
- Microsoft Graph API for email (credentials from Secrets Manager)
- AWS SNS for SMS (IAM role permission, no credentials needed)
- Twilio/WhatsApp Business API for WhatsApp (credentials from Secrets Manager)

---

## 4. Order Lifecycle State Machine

```
                    ┌──────────┐
                    │ pending  │◄── Order created, credits deducted
                    └────┬─────┘
                         │ Driver accepts
                    ┌────▼─────┐
                    │ accepted │◄── Driver assigned, other alerts stopped
                    └────┬─────┘
                         │ Driver scans QR / enters collection code
                    ┌────▼──────────┐
                    │  in_transit   │◄── PIN generated, Recipient notified
                    └────┬──────────┘
                         │ PIN validated + photo uploaded
                    ┌────▼─────┐
                    │delivered │◄── Driver wallet credited, PIN invalidated
                    └──────────┘

    Alternate paths:
    pending    → cancelled  (SP cancels before acceptance, credits refunded)
    accepted   → cancelled  (SP cancels, credits refunded, Driver notified)
    in_transit → disputed   (3 failed PIN attempts → Admin notified)
    disputed   → delivered  (Admin resolves in Driver's favour)
    disputed   → cancelled  (Admin resolves in SP's favour, credits refunded)
```

State transitions are enforced in the Order Lambda. Each transition emits an EventBridge event and writes an Audit_Log entry atomically via DynamoDB TransactWriteItems.

---

## 5. DynamoDB Table Designs

### 5.1 Main Table: `delivery-platform`

Single-table design. All entities share one table.

| Attribute | Type | Notes |
|-----------|------|-------|
| PK | String | Partition key — entity prefix + ID, e.g. `DRIVER#<id>` |
| SK | String | Sort key — entity type or sub-entity, e.g. `PROFILE` |
| GSI1PK | String | GSI 1 partition key |
| GSI1SK | String | GSI 1 sort key |
| GSI2PK | String | GSI 2 partition key |
| GSI2SK | String | GSI 2 sort key |
| entity_type | String | `DRIVER`, `SERVICE_PROVIDER`, `ORDER`, `AUDIT_LOG`, etc. |
| status | String | Current status of the entity |
| created_at | String | ISO 8601 UTC timestamp |
| updated_at | String | ISO 8601 UTC timestamp |
| ttl | Number | Unix epoch — used for PIN expiry only |

#### Entity Patterns

```
Driver Profile
  PK: DRIVER#<driver_id>       SK: PROFILE
  GSI1PK: STATUS#<status>      GSI1SK: DRIVER#<driver_id>
  GSI2PK: ZONE#<zone_id>       GSI2SK: DRIVER#<driver_id>

Service Provider Profile
  PK: SP#<sp_id>               SK: PROFILE
  GSI1PK: STATUS#<status>      GSI1SK: SP#<sp_id>

Order
  PK: ORDER#<order_id>         SK: ORDER
  GSI1PK: SP#<sp_id>           GSI1SK: created_at   (SP's order history)
  GSI2PK: DRIVER#<driver_id>   GSI2SK: created_at   (Driver's order history)
  GSI3PK: ZONE#<zone_id>       GSI3SK: STATUS#<status>#<created_at>

Audit Log Entry
  PK: AUDIT#<entity_id>        SK: <timestamp>#<ulid>
  GSI1PK: ACTOR#<actor_id>     GSI1SK: <timestamp>
  (no TTL — retained 7 years)

Driver Zone Selection
  PK: DRIVER#<driver_id>       SK: ZONE_SELECTION
  (updated in place; history captured in Audit_Log)

Credit Transaction
  PK: SP#<sp_id>               SK: CREDIT#<timestamp>#<ulid>
  GSI1PK: CREDIT_TX            GSI1SK: <timestamp>

Driver Wallet Entry
  PK: DRIVER#<driver_id>       SK: WALLET#<order_id>

PIN Record
  PK: ORDER#<order_id>         SK: PIN
  ttl: <unix epoch + 24h>      (auto-deleted after delivery)
```

#### GSI Summary

| GSI | PK | SK | Use case |
|-----|----|----|----------|
| GSI1 | STATUS#<status> | entity key | Admin: list by status |
| GSI2 | ZONE#<zone_id> | entity key | Dispatch: drivers in zone |
| GSI3 | ZONE#<zone_id> | STATUS#status#timestamp | Dispatch: pending orders in zone |

### 5.2 Audit Log Table: `delivery-platform-audit`

Separate table to enforce no-delete policy via IAM (Lambda roles have no `DeleteItem` permission on this table).

| Attribute | Type |
|-----------|------|
| PK | `AUDIT#<entity_id>` |
| SK | `<ISO_timestamp>#<ulid>` |
| event_type | String |
| actor_id | String |
| previous_state | Map |
| new_state | Map |
| metadata | Map |

---

## 6. Lambda Function Inventory

| Function | Trigger | Responsibility |
|----------|---------|----------------|
| `auth-handler` | API GW `/auth/*` | Registration, email verification, login, token refresh |
| `driver-handler` | API GW `/v1/drivers/*` | Profile CRUD, zone selection, document upload URLs |
| `provider-handler` | API GW `/v1/providers/*` | Profile CRUD, credit purchase, document upload URLs |
| `order-handler` | API GW `/v1/orders/*` | Order CRUD, state transitions, PIN validation |
| `dispatch-handler` | EventBridge `order.created` | Fan-out alerts to eligible drivers in zone via SQS |
| `notification-handler` | EventBridge / SQS | Routes notifications to Graph API / SNS / WhatsApp |
| `admin-handler` | API GW `/v1/admin/*` | User management, config, reports |
| `report-generator` | API GW (async) / EventBridge schedule | CSV/PDF report generation, stored in S3 |
| `wallet-handler` | EventBridge `order.delivered` | Credits driver wallet, updates SP stats |
| `cognito-trigger` | Cognito pre-token-generation | Injects group/profile claims into JWT |
| `audit-writer` | EventBridge (all domain events) | Writes immutable Audit_Log entries |

---

## 7. S3 Bucket Structure

### Bucket: `delivery-platform-documents-{env}`

```
documents/
  drivers/{driver_id}/
    national_id.{ext}
    drivers_license.{ext}
    vehicle_registration.{ext}
  providers/{sp_id}/
    business_certificate.{ext}
    tax_clearance.{ext}

delivery_photos/
  orders/{order_id}/
    photo_1.{ext}
    photo_2.{ext}
```

- Bucket is private; no public access
- Pre-signed URLs (15-minute expiry) issued by Lambda for upload and download
- Server-side encryption: SSE-KMS

### Bucket: `delivery-platform-reports-{env}`

```
reports/
  drivers/{driver_id}/{report_id}.{csv|pdf}
  providers/{sp_id}/{report_id}.{csv|pdf}
  admin/{report_id}.{csv|pdf}
```

- Pre-signed download URLs issued on report completion
- Objects expire after 7 days (S3 lifecycle rule)

### Bucket: `delivery-platform-frontend-{env}`

- Static React build artifacts
- CloudFront distribution as origin
- OAC (Origin Access Control) — no direct S3 access

---

## 8. API Gateway Structure and Versioning

```
/auth
  POST /auth/register          — Driver or SP registration
  POST /auth/login             — Returns Cognito JWT
  POST /auth/verify-email      — Email verification token exchange
  POST /auth/refresh           — Token refresh

/v1/drivers
  GET    /v1/drivers/me                    — Get own profile
  PUT    /v1/drivers/me                    — Update profile
  POST   /v1/drivers/me/documents          — Get pre-signed upload URL
  PUT    /v1/drivers/me/zone               — Set active zone
  GET    /v1/drivers/me/orders             — Order history
  GET    /v1/drivers/me/wallet             — Earnings summary
  GET    /v1/drivers/me/reports            — Generate/download earnings report

/v1/providers
  GET    /v1/providers/me                  — Get own profile
  PUT    /v1/providers/me                  — Update profile
  POST   /v1/providers/me/documents        — Get pre-signed upload URL
  GET    /v1/providers/me/credits          — Credit balance
  POST   /v1/providers/me/credits/purchase — Initiate credit purchase
  POST   /v1/orders                        — Create order
  GET    /v1/orders/{order_id}             — Get order status
  GET    /v1/providers/me/reports          — Generate/download delivery report

/v1/orders
  GET    /v1/orders/{order_id}             — Order detail (Driver/SP/Admin)
  POST   /v1/orders/{order_id}/accept      — Driver accepts order
  POST   /v1/orders/{order_id}/collect     — Driver confirms goods collection
  POST   /v1/orders/{order_id}/deliver     — Driver submits PIN + photo
  POST   /v1/orders/{order_id}/cancel      — SP cancels order

/v1/admin
  GET    /v1/admin/users                   — List all users
  PUT    /v1/admin/users/{user_id}/status  — Approve/reject/suspend
  GET    /v1/admin/orders                  — All orders with filters
  GET    /v1/admin/audit                   — Audit log query
  PUT    /v1/admin/config                  — Update system config
  GET    /v1/admin/reports                 — Generate admin reports
  GET    /v1/admin/metrics                 — Real-time dashboard metrics
```

Versioning strategy: `/v1` is the current stable version. Breaking changes ship as `/v2`. Both versions run concurrently during a configurable deprecation window (default 90 days, Admin-configurable). API Gateway stages map to Terraform workspaces (`staging`, `production`).

---

## 9. Notification Service Architecture

```
EventBridge Event
       │
       ▼
notification-handler Lambda
       │
       ├── channel == "email"
       │       └── Microsoft Graph API
       │               POST /v1.0/me/sendMail
       │               Auth: OAuth2 client_credentials
       │               Credentials: fetched from Secrets Manager
       │                 - GRAPH_CLIENT_ID
       │                 - GRAPH_CLIENT_SECRET
       │                 - GRAPH_TENANT_ID
       │
       ├── channel == "sms"
       │       └── AWS SNS
       │               sns.publish(PhoneNumber="+1...", Message="...")
       │               IAM role permission: sns:Publish
       │               No credentials needed — IAM-native
       │
       └── channel == "whatsapp"
               └── Twilio / WhatsApp Business API
                       Credentials: fetched from Secrets Manager
                         - WHATSAPP_ACCOUNT_SID
                         - WHATSAPP_AUTH_TOKEN
```

### Notification Events

| Event | Channel | Recipient | Content |
|-------|---------|-----------|---------|
| Driver registration | Email | Driver | Verification link |
| Driver approved | Email | Driver | Approval confirmation |
| Driver rejected | Email | Driver | Rejection reason |
| SP registration | Email | SP | Verification link |
| SP approved | Email | SP | Approval confirmation |
| SP rejected | Email | SP | Rejection reason |
| Order in_transit | Email/SMS/WhatsApp | Recipient | PIN + ETA |
| Order dispatch | SMS/Push | Driver | New order alert |
| Account lockout | Email | User | Lockout notification |
| PIN delivery | Email/SMS/WhatsApp | Recipient | 6-digit PIN |

### Retry Strategy

The notification Lambda uses SQS as a buffer with a dead-letter queue (DLQ). Failed notifications are retried up to 3 times with exponential backoff. DLQ messages trigger a CloudWatch alarm.

---

## 10. Credit and Financial Transaction Flow

```
SP initiates credit purchase
        │
        ▼
provider-handler validates SP status == "approved"
        │
        ▼
Third-party payment gateway webhook → payment.success event
        │
        ▼
wallet-handler Lambda
  DynamoDB TransactWriteItems:
    1. Increment SP credit balance (conditional: balance >= 0)
    2. Write CREDIT_TX record with amount, timestamp, payment ref
    3. Write AUDIT_LOG entry
        │
        ▼
Order creation: SP confirms order
  DynamoDB TransactWriteItems:
    1. Decrement SP credit balance (conditional: balance >= order_cost)
    2. Write ORDER record with status "pending"
    3. Write CREDIT_TX record (debit)
    4. Write AUDIT_LOG entry
        │
        ▼
Order delivered:
  DynamoDB TransactWriteItems:
    1. Increment Driver wallet by driver_earnings
    2. Update ORDER status to "delivered"
    3. Write WALLET entry
    4. Write AUDIT_LOG entry
```

All financial mutations use `TransactWriteItems` to guarantee atomicity. The conditional expression on credit balance prevents overdraft.

---

## 11. Admin Dashboard Architecture

The Admin React app communicates with `/v1/admin/*` endpoints. The dashboard home page polls `/v1/admin/metrics` every 30 seconds for real-time KPIs.

### Metrics Lambda

Aggregates from DynamoDB using GSI queries:
- Active orders: GSI3 query `STATUS#accepted` + `STATUS#in_transit`
- Registered drivers: GSI1 query `STATUS#approved` on driver entities
- Registered SPs: GSI1 query `STATUS#approved` on SP entities
- Revenue: sum of Commission fields from completed orders (pre-aggregated daily by a scheduled Lambda)
- Error rate: CloudWatch metric pulled via SDK

### Configuration Store

System config is stored as a single DynamoDB item:
```
PK: CONFIG    SK: SYSTEM
commission_rate: 15        (percent)
dispatch_timeout_seconds: 300
max_pin_retries: 3
credit_exchange_rate: 1.00
deprecation_period_days: 90
```

Admin writes to this item via `PUT /v1/admin/config`. The Lambda reads config on each invocation (cached in Lambda memory for 60 seconds via a module-level variable).

---

## 12. Security Architecture

### Authentication and Authorisation

- All API routes (except `/auth/*`) require a valid Cognito JWT in the `Authorization: Bearer` header
- API Gateway Cognito authorizer validates token signature and expiry
- Lambda functions extract group claims from JWT to enforce role-based access
- Admin routes additionally check `cognito:groups` contains `admins`

### Secrets Management

All credentials are stored in AWS Secrets Manager and fetched at Lambda cold start, then cached for the function lifetime:

| Secret Name | Contents |
|-------------|----------|
| `graph-api-credentials` | `client_id`, `client_secret`, `tenant_id` |
| `whatsapp-credentials` | `account_sid`, `auth_token` |
| `payment-gateway-credentials` | `api_key`, `webhook_secret` |

Lambda IAM roles have `secretsmanager:GetSecretValue` permission scoped to specific secret ARNs only.

### IAM Least Privilege

Each Lambda function has a dedicated IAM role. Example scoping:

| Function | DynamoDB | S3 | SNS | Secrets |
|----------|----------|----|-----|---------|
| `order-handler` | `GetItem`, `PutItem`, `UpdateItem`, `TransactWriteItems` on main table | — | — | — |
| `notification-handler` | `GetItem` on main table | — | `sns:Publish` | `GetSecretValue` on notification secrets |
| `audit-writer` | `PutItem` on audit table only | — | — | — |
| `driver-handler` | `GetItem`, `PutItem`, `UpdateItem` on main table | `s3:PutObject` pre-sign only | — | — |

### Data Protection

- DynamoDB: SSE with AWS-managed keys (can upgrade to CMK per environment)
- S3: SSE-KMS on both buckets
- All API traffic: TLS 1.2+ enforced at API Gateway
- Pre-signed S3 URLs: 15-minute expiry, scoped to specific object key
- PIN stored as bcrypt hash in DynamoDB; plaintext PIN sent only via notification channel

### Account Lockout

Cognito advanced security mode detects anomalous sign-in. Additionally, a custom Lambda trigger increments a failed-attempt counter in DynamoDB. After 5 failures, the trigger sets the Cognito user status to `FORCE_CHANGE_PASSWORD` (effectively locking) and emits a `account.locked` event to EventBridge, which triggers the notification Lambda to send a lockout email via Microsoft Graph API.

---

## 13. Terraform Module Structure

```
terraform/
├── main.tf                  — Root module, workspace-aware locals
├── variables.tf
├── outputs.tf
├── backend.tf               — S3 backend + DynamoDB state lock
├── modules/
│   ├── api_gateway/         — REST API, stages, usage plans, authorizer
│   ├── cognito/             — User pool, app clients, triggers
│   ├── dynamodb/            — Main table + audit table + GSIs
│   ├── lambda/              — Function packaging, IAM roles, layers
│   ├── s3/                  — Document, report, and frontend buckets
│   ├── cloudfront/          — Frontend CDN distribution
│   ├── eventbridge/         — Custom bus + rules
│   ├── sqs/                 — Notification queue + DLQ
│   ├── sns/                 — SMS topics and subscriptions
│   ├── secrets_manager/     — Secret resources (values injected via CI)
│   ├── iam/                 — Shared policies and role attachments
│   └── cloudwatch/          — Alarms, log groups, dashboards
└── environments/
    ├── staging.tfvars
    └── production.tfvars
```

### Workspace Strategy

```bash
terraform workspace new staging
terraform workspace new production
terraform apply -var-file=environments/staging.tfvars
```

Resource names are suffixed with `${terraform.workspace}` to prevent collision. The `backend.tf` uses a single S3 bucket with workspace-prefixed state keys.

---

## 14. Correctness Properties for Property-Based Testing

The following properties are suitable for implementation with a PBT library (e.g., Hypothesis for Python).

### 14.1 Credit Balance Invariants

- After any sequence of credit purchases and order deductions, the SP credit balance SHALL never be negative.
- `balance_after = balance_before + purchase_amount - deduction_amount` holds for every atomic transaction.
- Concurrent deductions on the same SP account SHALL be serialised; the final balance SHALL equal the sum of all individual changes.

### 14.2 Order State Machine Invariants

- For any Order, the sequence of status transitions SHALL follow only the edges defined in the state machine (Section 4). No transition outside the defined edges is permitted.
- An Order in terminal state (`delivered`, `cancelled`) SHALL NOT transition to any other state.
- For all Orders in status `delivered`: `created_at <= accepted_at <= collected_at <= delivered_at`.

### 14.3 PIN Round-Trip Property

- For any generated 6-digit PIN `p`: `validate(p, hash(p)) == True`.
- For any string `s` where `s != p`: `validate(s, hash(p)) == False`.
- After an Order reaches `delivered` or `disputed`, `validate(p, stored_hash) == False` (PIN invalidated).

### 14.4 Audit Log Completeness

- For any sequence of N state-changing operations on an entity, the Audit_Log for that entity SHALL contain exactly N entries.
- Audit_Log entries are append-only: no entry written at time T SHALL be absent at time T+1.

### 14.5 Commission Calculation Invariant

- For any Order: `driver_earnings + commission_amount == total_credit_cost`.
- `commission_amount == floor(total_credit_cost * commission_rate / 100)` (or ceiling — whichever is configured; must be consistent).
- Changing the commission rate SHALL NOT alter the `commission_amount` on any Order created before the change.

### 14.6 Notification Channel Round-Trip

- For any Recipient notification record: `deserialise(serialise(notification)) == notification`.
- For all valid notification payloads, serialisation to JSON and back SHALL produce an equivalent object.

### 14.7 Zone Dispatch Invariant

- For any Order in Zone Z, the set of Drivers alerted SHALL be exactly the set of approved Drivers whose active zone == Z at the time of dispatch.
- No Driver outside Zone Z SHALL receive an alert for an Order in Zone Z.

### 14.8 Report Idempotence

- Generating the same report twice for the same date range and entity SHALL produce identical output (given no new data in the range).
- `generate_report(params) == generate_report(params)` for any fixed dataset.

### 14.9 Pre-Signed URL Expiry

- A pre-signed S3 URL generated with a 15-minute TTL SHALL be valid at `T+14m` and invalid at `T+16m`.
- For any two pre-signed URLs for different object keys, the URLs SHALL be distinct.

### 14.10 Concurrent Credit Deduction Safety

- Given N concurrent Order confirmations by the same SP with total cost > current balance, exactly the subset of Orders whose cumulative cost fits within the balance SHALL succeed; the remainder SHALL be rejected with a credit-shortfall error.
- The final balance after all concurrent operations SHALL be >= 0.

---

## 15. Key Design Decisions

| Decision | Choice | Rationale |
|----------|--------|-----------|
| Single-table vs multi-table DynamoDB | Single-table | Reduces operational overhead; access patterns are well-defined |
| Email provider | Microsoft Graph API | Existing Azure AD tenant; no third-party email SaaS needed |
| SMS provider | AWS SNS | Native AWS, no third-party account, ~$0.00645/SMS, IAM-native auth |
| WhatsApp provider | Flexible (Twilio/WA Business API) | No clear winner yet; abstracted behind notification Lambda |
| State machine enforcement | Lambda + DynamoDB conditional writes | Prevents invalid transitions without a separate workflow engine |
| Audit log separation | Separate DynamoDB table | IAM policy prevents any Lambda from deleting audit records |
| Frontend framework | React | Stable ecosystem, mobile-adaptive, large talent pool |
| Real-time dispatch | EventBridge + SQS | Decoupled, retryable, no persistent connections needed |
| PIN storage | bcrypt hash | PIN is a secret; stored hash prevents exposure via DB read |
