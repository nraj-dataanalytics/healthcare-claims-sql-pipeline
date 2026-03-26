# Data Model

This document describes the relational data model implemented in the **Healthcare Claims Data Pipeline & Reporting System**.  The model is split into two layers: a normalized **OLTP** schema for transactional processing and a denormalized **OLAP** star schema for analytics.

## OLTP Schema (Normalized)

Tables in the `oltp` schema adhere to third normal form to eliminate redundancy, enforce referential integrity and support high‑throughput transactions【766509897637094†L33-L66】.  Primary keys uniquely identify each row; foreign keys link related tables.

### `patients`

| Column        | Data Type | Description |
|--------------|-----------|-------------|
| `patient_id` | `INT` | Primary key. Unique identifier for each patient. |
| `first_name` | `NVARCHAR(50)` | Patient's first name. |
| `last_name` | `NVARCHAR(50)` | Patient's last name. |
| `date_of_birth` | `DATE` | Date of birth used to derive age. |
| `gender` | `CHAR(1)` | Sex of the patient (M/F/O). |
| `address`, `city`, `state`, `zip_code` | `NVARCHAR` | Contact information. |
| `phone`, `email` | `NVARCHAR` | Optional contact details. |
| `created_at`, `updated_at` | `DATETIME` | Timestamps for auditing. |

### `providers`

| Column | Data Type | Description |
|-------|-----------|-------------|
| `provider_id` | `INT` | Primary key. Unique identifier for each provider (clinic or physician). |
| `provider_name` | `NVARCHAR(100)` | Name of the provider. |
| `specialty` | `NVARCHAR(100)` | Medical specialty (e.g., cardiology, pediatrics). |
| `address`, `city`, `state`, `zip_code` | `NVARCHAR` | Practice location. |
| `phone`, `email` | `NVARCHAR` | Contact details. |
| `created_at`, `updated_at` | `DATETIME` | Timestamps for auditing. |

### `procedures`

| Column | Data Type | Description |
|-------|-----------|-------------|
| `procedure_code` | `NVARCHAR(20)` | Primary key. Code identifying the procedure (e.g., CPT code). |
| `procedure_description` | `NVARCHAR(200)` | Human readable description. |
| `procedure_category` | `NVARCHAR(100)` | Category (consultation, surgery, diagnostic, therapy). |
| `procedure_cost` | `DECIMAL(12,2)` | Base cost used to benchmark claims. |
| `created_at`, `updated_at` | `DATETIME` | Timestamps for auditing. |

### `claims`

| Column | Data Type | Description |
|-------|-----------|-------------|
| `claim_id` | `INT` | Primary key. Unique identifier for each claim. |
| `patient_id` | `INT` | Foreign key to `patients.patient_id`. |
| `provider_id` | `INT` | Foreign key to `providers.provider_id`. |
| `procedure_code` | `NVARCHAR(20)` | Foreign key to `procedures.procedure_code`. |
| `claim_date` | `DATE` | Date the claim was submitted. |
| `claim_amount` | `DECIMAL(12,2)` | Amount billed for the claim. Enforced positive by trigger. |
| `diagnosis_code` | `NVARCHAR(20)` | ICD‑10 or other diagnosis code associated with the claim. |
| `claim_status` | `NVARCHAR(20)` | Status: Submitted, Approved, Rejected, Pending. |
| `created_at`, `updated_at` | `DATETIME` | Timestamps for auditing. |

### `payments`

| Column | Data Type | Description |
|-------|-----------|-------------|
| `payment_id` | `INT` | Primary key. |
| `claim_id` | `INT` | Foreign key to `claims.claim_id`. A claim can have multiple payments. |
| `payment_amount` | `DECIMAL(12,2)` | Amount paid. |
| `payment_date` | `DATE` | Date payment was issued. |
| `payment_status` | `NVARCHAR(20)` | Status: Paid, Partial, Unpaid. |
| `created_at`, `updated_at` | `DATETIME` | Timestamps for auditing. |

### Support Tables

* `staging.staging_claims` – Raw incoming records used by the ETL process.  Columns mirror the claims table but allow NULLs.
* `staging.etl_log` – High‑level process log capturing run date, number of rows loaded/failed, status and messages.
* `staging.etl_errors` – Row‑level errors encountered during ETL.
* `oltp.claims_audit` & `oltp.payments_audit` – Audit tables populated by triggers to store before/after values when records are inserted, updated or deleted【378066324171672†L193-L251】.

## OLAP Schema (Star Schema)

A star schema is a denormalized structure with a central **fact table** surrounded by **dimension tables**【914096396318979†L123-L139】.  It is designed for OLAP workloads where fast, intuitive queries are paramount.  Denormalization reduces the number of joins, thereby improving performance but increasing storage and redundancy.

### Dimensions

| Table | Description |
|-------|-------------|
| `mart.dim_date` | Calendar attributes for each day. The `date_key` is an integer in the `YYYYMMDD` format. Columns include year, quarter, month, day, month_name, day_name, and day_of_week. |
| `mart.dim_patient` | Denormalized patient attributes with a surrogate key (`patient_key`). Includes patient_id (business key), full_name, age, gender, state and a pre‑computed risk score. |
| `mart.dim_provider` | Denormalized provider attributes with surrogate key (`provider_key`). Includes provider_id (business key), provider_name, specialty and state. |
| `mart.dim_procedure` | Denormalized procedure attributes with surrogate key (`procedure_key`). Includes procedure_code (business key), category, description and cost. |

### Fact Table

| Table | Description |
|-------|-------------|
| `mart.fact_claims` | Each row represents a single claim (grain: claim). It references the dimension tables via surrogate keys and stores measures such as `claim_amount`, `payment_amount`, and `claim_count`.  A Boolean `is_high_risk` flags claims associated with patients whose risk score exceeds a threshold.  Additional measures can be added as needed. |

### Reporting Views and Tables

* `mart.vw_claim_summary` – Daily aggregation of claims showing counts and amounts by status.
* `mart.vw_provider_performance` – Provider‑level summary including claim statistics, payments and approval rates.
* `mart.vw_patient_history` – Patient‑level summary including total claims, total amounts, last claim date and risk score.
* `mart.daily_claims_report` – Persisted daily summary generated by `sp_generate_daily_report`.
* `mart.anomaly_results` – Records flagged by `sp_detect_anomalies` as potential fraud or outliers.

## Rationale for Dimensional Modelling

The star schema used here is intentionally denormalized to accelerate analytical queries and simplify use by business users and BI tools.  Fivetran notes that a star schema organizes data into a **central fact table linked to multiple dimension tables**, enabling faster reporting at the cost of some redundancy【914096396318979†L123-L139】.  Denormalized structures require fewer joins and are broadly compatible with BI platforms【914096396318979†L169-L178】.  In contrast, the OLTP schema remains normalized to maintain data integrity and support high‑volume transactional operations【766509897637094†L33-L66】.