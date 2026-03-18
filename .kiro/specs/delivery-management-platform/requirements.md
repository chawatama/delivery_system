# Requirements Document

## Introduction

A decoupled, cloud-native delivery management platform hosted on AWS that connects restaurants, supermarkets, and stores (Service Providers) with independent delivery drivers (Drivers) to fulfill last-mile delivery orders in real time. The platform handles driver and service provider onboarding with document verification, zone-based order dispatching, real-time order tracking, delivery confirmation via PIN and photo, a credit-based payment model with transparent commission splits, comprehensive reporting and analytics, and a fully configurable administration dashboard. The system exposes both a mobile-adaptive web interface and a public REST API for third-party integration. All infrastructure is provisioned on AWS using Terraform.

---

## Glossary

- **System**: The delivery management platform as a whole
- **Driver**: An individual who registers a vehicle and delivers orders
- **Service_Provider**: A restaurant, supermarket, or store that requests deliveries
- **Admin**: The platform operator with full system access
- **Recipient**: The end customer who receives a delivered order
- **Order**: A delivery request created by a Service_Provider
- **Zone**: A geographic area a Driver selects to operate in for a given day
- **Credit**: A unit of platform currency purchased by Service_Providers to pay for deliveries
- **Commission**: The platform's fee deducted from each Order's Credit cost
- **PIN**: A one-time numeric code sent to the Recipient to confirm delivery
- **Document**: An uploaded file (ID, driver's license, vehicle registration, business certificate, etc.)
- **Profile**: A Driver's or Service_Provider's account record
- **Notification**: An alert sent via Email (Microsoft Graph API), WhatsApp, or SMS (AWS SNS)
- **Email_Service**: The Microsoft Graph API used to send all outbound email notifications; requires an Azure AD app registration with client ID, client secret, and tenant ID stored in AWS Secrets Manager
- **SMS_Service**: AWS Simple Notification Service (SNS) used to send all outbound SMS notifications; a managed AWS service with native Lambda integration billed per message (~$0.00645/SMS), requiring no third-party account
- **API**: The RESTful HTTP interface exposed by API Gateway
- **Dashboard**: The Admin's web-based analytics and management interface
- **Report**: A structured data export covering finance, sales, service, or system metrics
- **Wallet**: The Driver's accumulated earnings record
- **Audit_Log**: An immutable record of every system event and transaction

---

## Requirements

### Requirement 1: Driver Registration and Profile Creation

**User Story:** As a Driver, I want to create a profile and upload my identity and vehicle documents, so that I can be verified and approved to accept delivery orders.

#### Acceptance Criteria

1. THE System SHALL allow a Driver to register by providing full name, email address, phone number, and password.
2. WHEN a Driver submits registration, THE Email_Service SHALL send an email verification link to the provided email address via Microsoft Graph API within 60 seconds.
3. WHEN a Driver's email is verified, THE System SHALL allow the Driver to complete their Profile by uploading a national ID, driver's license, and vehicle registration document.
4. THE System SHALL accept document uploads in PDF, JPEG, and PNG formats with a maximum file size of 10 MB per file.
5. WHEN a Driver uploads documents, THE System SHALL store the files in S3 and record the S3 object keys against the Driver's Profile in DynamoDB.
6. WHEN an Admin approves a Driver's documents, THE System SHALL set the Driver's Profile status to "approved" and send a Notification to the Driver via the Email_Service (Microsoft Graph API).
7. IF a Driver submits incomplete or unreadable documents, THEN THE System SHALL set the Driver's Profile status to "rejected" and send a Notification via the Email_Service (Microsoft Graph API) stating the reason.
8. THE System SHALL record a timestamped Audit_Log entry for every Profile status change.

---

### Requirement 2: Service Provider Registration and Approval

**User Story:** As a Service_Provider, I want to register my business and upload legal documents, so that I can be approved to request deliveries.

#### Acceptance Criteria

1. THE System SHALL allow a Service_Provider to register by providing business name, business address, contact email, phone number, and password.
2. WHEN a Service_Provider submits registration, THE System SHALL require upload of at least one proof-of-business document (e.g., business registration certificate or tax clearance).
3. THE System SHALL accept document uploads in PDF, JPEG, and PNG formats with a maximum file size of 10 MB per file.
4. WHEN an Admin approves a Service_Provider's documents, THE System SHALL set the Service_Provider's Profile status to "approved" and send a Notification to the Service_Provider via the Email_Service (Microsoft Graph API).
5. IF a Service_Provider's documents are rejected, THEN THE System SHALL send a Notification to the Service_Provider via the Email_Service (Microsoft Graph API) stating the rejection reason.
6. WHILE a Service_Provider's Profile status is not "approved", THE System SHALL prevent the Service_Provider from creating Orders or purchasing Credits.
7. THE System SHALL record a timestamped Audit_Log entry for every Service_Provider Profile status change.

---

### Requirement 3: Zone Selection for Drivers

**User Story:** As a Driver, I want to select the zone I will operate in each day, so that I only receive Order alerts relevant to my working area.

#### Acceptance Criteria

1. THE System SHALL present a Driver with a list of available Zones to select from.
2. WHEN a Driver selects a Zone, THE System SHALL record the Zone selection with a timestamp against the Driver's Profile.
3. THE System SHALL allow a Driver to change their active Zone no more than once every 24 hours.
4. IF a Driver attempts to change their Zone before 24 hours have elapsed since the last change, THEN THE System SHALL reject the request and return the time remaining until the next change is permitted.
5. WHILE a Driver has an active Zone selected, THE System SHALL route only Orders originating from that Zone to the Driver.
6. THE System SHALL record a timestamped Audit_Log entry for every Zone selection or change.

---

### Requirement 4: Order Creation by Service Providers

**User Story:** As a Service_Provider, I want to create a delivery Order, so that a Driver can be dispatched to collect and deliver goods to a Recipient.

#### Acceptance Criteria

1. WHEN a Service_Provider creates an Order, THE System SHALL require the Recipient's name, delivery address, contact phone number, and preferred Notification channel (Email, WhatsApp, or SMS).
2. WHEN an Order is created, THE System SHALL calculate the Credit cost, Commission amount, and Driver earnings and display all three values to the Service_Provider before the Order is confirmed.
3. WHEN a Service_Provider confirms an Order, THE System SHALL deduct the required Credits from the Service_Provider's account atomically.
4. IF a Service_Provider's Credit balance is insufficient to cover an Order, THEN THE System SHALL reject the Order creation and return the Credit shortfall amount.
5. WHEN an Order is confirmed, THE System SHALL generate a unique Order ID and record the Order in DynamoDB with status "pending".
6. THE System SHALL record a timestamped Audit_Log entry for every Order creation and status transition.

---

### Requirement 5: Real-Time Order Dispatch and Driver Alerts

**User Story:** As a Driver, I want to receive real-time alerts for Orders in my Zone, so that I can accept and fulfill deliveries promptly.

#### Acceptance Criteria

1. WHEN a new Order is created in a Zone, THE System SHALL send an alert Notification to all approved Drivers with an active Zone matching the Order's Zone within 30 seconds.
2. WHEN a Driver accepts an Order, THE System SHALL set the Order status to "accepted" and stop alerting other Drivers for that Order.
3. IF no Driver accepts an Order within a configurable timeout period (default 5 minutes, set by Admin), THEN THE System SHALL re-broadcast the alert to all eligible Drivers in the Zone.
4. WHEN a Driver accepts an Order, THE System SHALL provide the Driver with the Service_Provider's name, pickup address, and Order details.
5. THE System SHALL prevent a Driver from accepting more than one active Order simultaneously unless the Admin has enabled multi-order mode for that Driver.

---

### Requirement 6: Goods Collection Confirmation

**User Story:** As a Driver, I want to scan or confirm receipt of goods at the pickup location, so that the Service_Provider has proof the goods were collected.

#### Acceptance Criteria

1. WHEN a Driver arrives at the pickup location, THE System SHALL allow the Driver to confirm goods receipt by scanning a QR code or entering a collection reference code provided by the Service_Provider.
2. WHEN goods receipt is confirmed, THE System SHALL set the Order status to "in_transit" and record a timestamp.
3. WHEN goods receipt is confirmed, THE System SHALL send a Notification to the Recipient containing the delivery PIN and estimated delivery details.
4. THE System SHALL record a timestamped Audit_Log entry when goods receipt is confirmed.

---

### Requirement 7: Delivery Navigation

**User Story:** As a Driver, I want to access navigation to the Recipient's address from within the platform, so that I can reach the delivery location efficiently.

#### Acceptance Criteria

1. WHEN an Order status is "in_transit", THE System SHALL provide the Driver with the Recipient's full delivery address formatted for use with a third-party navigation service (e.g., a deep-link URL to Google Maps or Apple Maps).
2. THE System SHALL display the Recipient's phone number to the Driver while the Order is "in_transit" to allow direct contact if needed.

---

### Requirement 8: Delivery Confirmation via PIN and Photo

**User Story:** As a Driver, I want to capture a photo and collect the Recipient's PIN at delivery, so that proof of delivery is recorded for all parties.

#### Acceptance Criteria

1. WHEN a Driver arrives at the delivery address, THE System SHALL require the Driver to upload at least one photo of the delivered goods before the delivery can be marked complete.
2. THE System SHALL accept delivery photos in JPEG and PNG formats with a maximum file size of 10 MB per photo.
3. WHEN a Driver uploads delivery photos, THE System SHALL store the files in S3 and associate the S3 object keys with the Order record.
4. WHEN a Driver submits the Recipient's PIN, THE System SHALL validate the PIN against the value generated for that Order.
5. WHEN the PIN is validated successfully, THE System SHALL set the Order status to "delivered" and record a delivery timestamp.
6. IF the PIN entered by the Driver does not match the Order's PIN, THEN THE System SHALL reject the delivery confirmation and allow the Driver to re-enter the PIN up to 3 times.
7. IF a Driver exceeds 3 failed PIN attempts, THEN THE System SHALL escalate the Order to "disputed" status and notify the Admin.
8. THE System SHALL record a timestamped Audit_Log entry for every delivery confirmation attempt and outcome.

---

### Requirement 9: PIN Generation and Recipient Notification

**User Story:** As a Recipient, I want to receive a secure PIN via my preferred channel, so that I can confirm receipt of my delivery.

#### Acceptance Criteria

1. WHEN an Order transitions to "in_transit", THE System SHALL generate a cryptographically random 6-digit numeric PIN unique to that Order.
2. THE System SHALL send the PIN to the Recipient via the channel selected at Order creation: Email via the Email_Service (Microsoft Graph API), WhatsApp via a third-party WhatsApp Business API integration, or SMS via the SMS_Service (AWS SNS); delivery SHALL occur within 60 seconds of the Order transitioning to "in_transit".
3. THE System SHALL NOT expose the PIN in any API response accessible to the Driver or Service_Provider.
4. WHEN an Order is marked "delivered" or "disputed", THE System SHALL invalidate the PIN so it cannot be reused.
5. THE System SHALL record a timestamped Audit_Log entry for every PIN generation and delivery attempt.

---

### Requirement 10: Credit Purchase by Service Providers

**User Story:** As a Service_Provider, I want to purchase Credits, so that I can fund delivery Orders on the platform.

#### Acceptance Criteria

1. THE System SHALL allow an approved Service_Provider to purchase Credits using a supported payment method integrated via a third-party payment gateway.
2. WHEN a payment is successfully processed, THE System SHALL credit the Service_Provider's account with the corresponding Credit amount within 60 seconds.
3. IF a payment fails, THEN THE System SHALL return an error message to the Service_Provider and leave the Credit balance unchanged.
4. THE System SHALL record a timestamped Audit_Log entry for every Credit purchase attempt and outcome.
5. THE System SHALL allow the Admin to configure the Credit-to-currency exchange rate.

---

### Requirement 11: Transparent Commission and Earnings Model

**User Story:** As a Service_Provider, Driver, and Admin, I want full visibility of the cost breakdown per Order, so that all parties understand the financial split before and after each transaction.

#### Acceptance Criteria

1. WHEN an Order is created, THE System SHALL display the total Credit cost, the Commission amount retained by the platform, and the Driver earnings amount to the Service_Provider before Order confirmation.
2. WHEN an Order is delivered, THE System SHALL credit the Driver's Wallet with the Driver earnings amount calculated at Order creation.
3. THE System SHALL allow the Admin to configure the Commission percentage rate.
4. WHEN the Commission rate is changed by the Admin, THE System SHALL apply the new rate only to Orders created after the change; existing Orders SHALL retain the rate at which they were created.
5. THE System SHALL record a timestamped Audit_Log entry for every Commission rate change.

---

### Requirement 12: Driver Wallet and Earnings Reporting

**User Story:** As a Driver, I want to see my earnings per delivery and cumulative totals, so that I can track my income.

#### Acceptance Criteria

1. THE System SHALL display to the Driver the earnings amount for each completed Order in their delivery history.
2. THE System SHALL display to the Driver their total earnings month-to-date and year-to-date, calculated from completed Order records.
3. WHEN a Driver requests an earnings report, THE System SHALL generate a downloadable report in CSV or PDF format covering the requested date range.
4. THE System SHALL update the Driver's earnings totals within 60 seconds of an Order being marked "delivered".

---

### Requirement 13: Service Provider Delivery Statistics and Reports

**User Story:** As a Service_Provider, I want full statistics on my deliveries and Credit usage, so that I can manage my operations and costs.

#### Acceptance Criteria

1. THE System SHALL display to the Service_Provider a summary of total Orders placed, Orders delivered, Orders disputed, and Credits consumed for any selected date range.
2. WHEN a Service_Provider requests a report, THE System SHALL generate a downloadable report in CSV or PDF format covering Orders, Credit usage, and per-Order cost breakdowns for the requested date range.
3. THE System SHALL update Service_Provider statistics within 60 seconds of an Order status change.

---

### Requirement 14: Admin Dashboard and System Management

**User Story:** As an Admin, I want a comprehensive dashboard with full system access, so that I can monitor performance, manage users, and configure all platform settings.

#### Acceptance Criteria

1. THE System SHALL provide the Admin with a web-based Dashboard displaying real-time metrics including total active Orders, total registered Drivers, total registered Service_Providers, platform revenue (Commission collected), and system error rate.
2. THE System SHALL allow the Admin to view, approve, reject, suspend, or delete any Driver or Service_Provider Profile.
3. THE System SHALL allow the Admin to view all Orders and their full Audit_Log history.
4. THE System SHALL allow the Admin to configure all system-level settings including Commission rate, Order dispatch timeout, Zone definitions, Credit exchange rate, maximum PIN retry attempts, and Notification channel availability.
5. WHEN an Admin changes a system setting, THE System SHALL apply the change immediately and record a timestamped Audit_Log entry including the previous value, new value, and Admin identity.
6. THE System SHALL allow the Admin to generate Reports covering finance, sales, service performance, and system analytics for any date range.
7. THE System SHALL allow the Admin to export any Report in CSV or PDF format.
8. THE System SHALL restrict Dashboard access to authenticated Admin accounts only.

---

### Requirement 15: Public REST API for Third-Party Integration

**User Story:** As a Service_Provider, I want to integrate the platform into my existing systems via API, so that I can automate Order creation and track deliveries programmatically.

#### Acceptance Criteria

1. THE System SHALL expose a versioned REST API via AWS API Gateway that allows Service_Providers to authenticate, create Orders, query Order status, and retrieve delivery reports.
2. THE System SHALL authenticate all API requests using API keys or OAuth 2.0 bearer tokens issued per Service_Provider account.
3. WHEN an API request is received with an invalid or expired credential, THE System SHALL return an HTTP 401 response within 500ms.
4. THE System SHALL enforce rate limiting on the API, with limits configurable by the Admin per Service_Provider account.
5. THE System SHALL version the API such that breaking changes are introduced only in new major versions, and prior versions remain available for a configurable deprecation period set by the Admin.
6. THE System SHALL provide API documentation accessible at a public URL.

---

### Requirement 16: Mobile-Adaptive Web Interface

**User Story:** As a Driver or Service_Provider, I want to access the platform through a mobile-friendly web browser, so that I can manage my work from any device.

#### Acceptance Criteria

1. THE System SHALL serve a web interface that renders correctly on screen widths from 320px to 2560px without horizontal scrolling.
2. THE System SHALL achieve a Google Lighthouse mobile performance score of 80 or above on the primary Driver and Service_Provider views.
3. THE System SHALL support the latest two major versions of Chrome, Firefox, Safari, and Edge browsers.
4. WHEN a Driver or Service_Provider session token expires, THE System SHALL redirect the user to the login page and preserve the intended destination URL for post-login redirect.

---

### Requirement 17: Audit Logging and Traceability

**User Story:** As an Admin, I want every transaction and system event logged immutably, so that I can trace any action for compliance, dispute resolution, and analytics.

#### Acceptance Criteria

1. THE System SHALL write an Audit_Log entry for every state-changing event including Profile changes, Order transitions, Credit transactions, PIN events, Zone changes, and Admin configuration changes.
2. WHEN an Audit_Log entry is written, THE System SHALL record at minimum: event type, entity ID, actor identity, timestamp (UTC), previous state, and new state.
3. THE System SHALL retain Audit_Log entries for a minimum of 7 years.
4. THE System SHALL prevent modification or deletion of Audit_Log entries by any user including Admin accounts.
5. THE System SHALL allow the Admin to query Audit_Log entries by entity ID, event type, actor identity, and date range.

---

### Requirement 18: Data Collection and Analytics

**User Story:** As an Admin, I want maximum data points collected on all platform activity, so that the data can be used for analytics and future monetisation.

#### Acceptance Criteria

1. THE System SHALL capture and store the following data points for every Order: creation timestamp, acceptance timestamp, collection timestamp, delivery timestamp, Zone, Service_Provider ID, Driver ID, Recipient notification channel, Credit cost, Commission amount, Driver earnings, and delivery photo S3 keys.
2. THE System SHALL capture and store Driver activity data including login timestamps, Zone selections, Orders accepted, Orders completed, and earnings per session.
3. THE System SHALL capture and store Service_Provider activity data including login timestamps, Orders created, Credits purchased, and Credits consumed.
4. THE System SHALL make aggregated analytics data available to the Admin Dashboard with filtering by date range, Zone, Service_Provider, and Driver.
5. THE System SHALL store raw event data in a format suitable for future export to a data warehouse or analytics service.

---

### Requirement 19: Scalability and High Availability

**User Story:** As the platform operator, I want the system to scale automatically and remain available under high load, so that financial transactions and real-time Order processing are never disrupted.

#### Acceptance Criteria

1. THE System SHALL use AWS Lambda for all backend compute, enabling automatic scaling in response to concurrent request volume without manual intervention.
2. THE System SHALL use DynamoDB with on-demand capacity mode to handle variable read and write throughput without pre-provisioning.
3. THE System SHALL use S3 for all document and photo storage, providing durable object storage with 99.999999999% (11 nines) durability.
4. WHEN a Lambda function invocation fails due to a transient error, THE System SHALL retry the invocation up to 3 times with exponential backoff before marking the event as failed.
5. THE System SHALL deploy across at least 2 AWS Availability Zones to ensure continued operation if one Availability Zone becomes unavailable.
6. THE System SHALL use AWS SNS as the managed SMS notification service, enabling automatic scaling of SMS delivery without provisioning dedicated messaging infrastructure.

---

### Requirement 20: Infrastructure as Code

**User Story:** As the platform operator, I want all AWS infrastructure defined in Terraform, so that environments can be provisioned, updated, and destroyed reproducibly.

#### Acceptance Criteria

1. THE System SHALL define all AWS resources (Lambda functions, API Gateway, DynamoDB tables, S3 buckets, IAM roles, AWS SNS topics, and AWS Secrets Manager secrets) as Terraform configuration files.
2. THE System SHALL use Terraform workspaces or variable files to support at least two environments: staging and production.
3. WHEN Terraform is applied to a clean AWS account with valid credentials, THE System SHALL provision all required infrastructure without manual steps.
4. THE System SHALL store Terraform state in an S3 backend with DynamoDB state locking to prevent concurrent state corruption.

---

### Requirement 21: Security and Data Protection

**User Story:** As the platform operator, I want all data protected in transit and at rest, so that Driver, Service_Provider, and Recipient data is secure and compliant.

#### Acceptance Criteria

1. THE System SHALL encrypt all data in transit using TLS 1.2 or higher.
2. THE System SHALL encrypt all data at rest in DynamoDB and S3 using AWS-managed keys (SSE) or customer-managed KMS keys.
3. THE System SHALL apply the principle of least privilege to all IAM roles, granting each Lambda function only the permissions required for its specific task.
4. THE System SHALL validate and sanitise all inputs received via the API before processing to prevent injection attacks.
5. WHEN a user account has 5 consecutive failed login attempts, THE System SHALL lock the account for 15 minutes and send a Notification to the account's registered email address via the Email_Service (Microsoft Graph API).
6. THE System SHALL store all passwords as salted hashes using bcrypt with a minimum cost factor of 12.
7. THE System SHALL store all Microsoft Graph API credentials (Azure AD client ID, client secret, and tenant ID) in AWS Secrets Manager and SHALL NOT hardcode these values in application code or Terraform configuration files.
