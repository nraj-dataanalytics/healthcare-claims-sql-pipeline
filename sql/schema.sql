-- ================================================================
--  File:        schema.sql
--  Description: Defines the complete database schema for the
--               Healthcare Claims Data Pipeline & Reporting System.
--               This script creates both the OLTP (normalized) and
--               OLAP (dimensional) structures, along with supporting
--               objects such as staging, logging and audit tables.
--
--  Project:     Healthcare Claims Data Pipeline & Reporting System
--  Author:      Data Engineering Team
--  Date:        2026‑03‑25
--
--  Notes:
--    • This script is designed for Microsoft SQL Server (T‑SQL) and can
--      be adapted to other ANSI SQL platforms with minor changes.
--    • Run this script in an empty database to create all required
--      objects. The schema names are explicit to avoid ambiguity.
--    • Normalization principles are applied in the OLTP schema while
--      denormalized structures are used in the OLAP star schema for
--      analytics【766509897637094†L33-L66】【914096396318979†L123-L139】.
-- ================================================================

/*
==============================================================
 SECTION 1: Supporting Schemas
--------------------------------------------------------------
Create dedicated schemas to logically separate the objects.  
A staging schema holds raw data, an oltp schema hosts
transactional tables, and a mart schema contains dimensional
structures for analytics.
==============================================================
*/
IF NOT EXISTS (SELECT 1 FROM sys.schemas WHERE name = 'staging')
    EXEC('CREATE SCHEMA staging');

IF NOT EXISTS (SELECT 1 FROM sys.schemas WHERE name = 'oltp')
    EXEC('CREATE SCHEMA oltp');

IF NOT EXISTS (SELECT 1 FROM sys.schemas WHERE name = 'mart')
    EXEC('CREATE SCHEMA mart');

/*
==============================================================
 SECTION 2: OLTP TABLES
--------------------------------------------------------------
The OLTP layer is normalized to 3rd normal form (3NF) to
support transactional integrity, minimize redundancy and
ensure efficient updates【766509897637094†L33-L66】. Primary and foreign keys
enforce referential integrity. Additional columns such as
created_at and updated_at track record lifecycle.
==============================================================
*/

-- Patients table: stores demographic information for each
-- individual insured by the company.
CREATE TABLE oltp.patients (
    patient_id       INT            NOT NULL PRIMARY KEY,
    first_name       NVARCHAR(50)   NOT NULL,
    last_name        NVARCHAR(50)   NOT NULL,
    date_of_birth    DATE           NOT NULL,
    gender           CHAR(1)        NOT NULL,
    address          NVARCHAR(200)  NOT NULL,
    city             NVARCHAR(100)  NOT NULL,
    state            NVARCHAR(50)   NOT NULL,
    zip_code         NVARCHAR(10)   NOT NULL,
    phone            NVARCHAR(20)   NULL,
    email            NVARCHAR(100)  NULL,
    created_at       DATETIME       DEFAULT GETDATE(),
    updated_at       DATETIME       DEFAULT GETDATE()
);

-- Providers table: holds information about healthcare
-- providers such as clinics, hospitals or individual doctors.
CREATE TABLE oltp.providers (
    provider_id      INT            NOT NULL PRIMARY KEY,
    provider_name    NVARCHAR(100)  NOT NULL,
    specialty        NVARCHAR(100)  NOT NULL,
    address          NVARCHAR(200)  NOT NULL,
    city             NVARCHAR(100)  NOT NULL,
    state            NVARCHAR(50)   NOT NULL,
    zip_code         NVARCHAR(10)   NOT NULL,
    phone            NVARCHAR(20)   NULL,
    email            NVARCHAR(100)  NULL,
    created_at       DATETIME       DEFAULT GETDATE(),
    updated_at       DATETIME       DEFAULT GETDATE()
);

-- Procedures table: catalog of billable procedures and their
-- base costs. Kept in a separate table to avoid repetition
-- across claims【766509897637094†L33-L66】.
CREATE TABLE oltp.procedures (
    procedure_code       NVARCHAR(20)  NOT NULL PRIMARY KEY,
    procedure_description NVARCHAR(200) NOT NULL,
    procedure_category    NVARCHAR(100) NOT NULL,
    procedure_cost        DECIMAL(12,2) NOT NULL,
    created_at            DATETIME      DEFAULT GETDATE(),
    updated_at            DATETIME      DEFAULT GETDATE()
);

-- Claims table: captures individual insurance claims filed
-- by patients with reference to providers and procedures.
-- Contains claim status and diagnosis code for classification.
CREATE TABLE oltp.claims (
    claim_id        INT            NOT NULL PRIMARY KEY,
    patient_id      INT            NOT NULL REFERENCES oltp.patients(patient_id),
    provider_id     INT            NOT NULL REFERENCES oltp.providers(provider_id),
    procedure_code  NVARCHAR(20)   NOT NULL REFERENCES oltp.procedures(procedure_code),
    claim_date      DATE           NOT NULL,
    claim_amount    DECIMAL(12,2)  NOT NULL,
    diagnosis_code  NVARCHAR(20)   NOT NULL,
    claim_status    NVARCHAR(20)   NOT NULL CHECK (claim_status IN ('Submitted','Approved','Rejected','Pending')),
    created_at      DATETIME       DEFAULT GETDATE(),
    updated_at      DATETIME       DEFAULT GETDATE()
);

-- Payments table: records payments made against claims. A
-- claim may have multiple payment records (e.g., partial
-- payments). The payment_status indicates whether the
-- payment satisfied the claim fully.
CREATE TABLE oltp.payments (
    payment_id      INT            NOT NULL PRIMARY KEY,
    claim_id        INT            NOT NULL REFERENCES oltp.claims(claim_id),
    payment_amount  DECIMAL(12,2)  NOT NULL,
    payment_date    DATE           NOT NULL,
    payment_status  NVARCHAR(20)   NOT NULL CHECK (payment_status IN ('Paid','Partial','Unpaid')),
    created_at      DATETIME       DEFAULT GETDATE(),
    updated_at      DATETIME       DEFAULT GETDATE()
);

-- Indexes to optimize frequent queries. These composite
-- indexes support lookups by foreign keys and date ranges.
CREATE INDEX IX_claims_patient_date ON oltp.claims(patient_id, claim_date);
CREATE INDEX IX_claims_provider_date ON oltp.claims(provider_id, claim_date);
CREATE INDEX IX_payments_claim_date ON oltp.payments(claim_id, payment_date);

/*
==============================================================
 SECTION 3: STAGING AND LOGGING TABLES
--------------------------------------------------------------
The staging table receives raw data from external sources
before cleansing. The etl_log and etl_errors tables
record the status of each pipeline run and any row-level
errors encountered during processing.
==============================================================
*/

-- Staging table to hold raw claim data prior to cleaning.
CREATE TABLE staging.staging_claims (
    claim_id        INT            NULL,
    patient_id      INT            NULL,
    provider_id     INT            NULL,
    procedure_code  NVARCHAR(20)   NULL,
    claim_date      DATE           NULL,
    claim_amount    DECIMAL(12,2)  NULL,
    diagnosis_code  NVARCHAR(20)   NULL,
    claim_status    NVARCHAR(20)   NULL,
    created_at      DATETIME       NULL,
    updated_at      DATETIME       NULL
);

-- Logging table to capture high‑level ETL run details.
CREATE TABLE staging.etl_log (
    log_id          INT            IDENTITY(1,1) PRIMARY KEY,
    run_date        DATETIME       NOT NULL DEFAULT GETDATE(),
    process_name    NVARCHAR(100)  NOT NULL,
    rows_loaded     INT            NULL,
    rows_failed     INT            NULL,
    status          NVARCHAR(20)   NOT NULL,
    message         NVARCHAR(4000) NULL,
    start_time      DATETIME       NOT NULL,
    end_time        DATETIME       NOT NULL
);

-- Error table to record row‑level issues during ETL.
CREATE TABLE staging.etl_errors (
    error_id        INT            IDENTITY(1,1) PRIMARY KEY,
    run_date        DATETIME       NOT NULL DEFAULT GETDATE(),
    process_name    NVARCHAR(100)  NOT NULL,
    claim_id        INT            NULL,
    error_message   NVARCHAR(4000) NOT NULL,
    error_time      DATETIME       NOT NULL DEFAULT GETDATE()
);

/*
==============================================================
 SECTION 4: AUDIT TABLES
--------------------------------------------------------------
Audit tables store before/after values when data changes.
Triggers populate these tables automatically during
inserts, updates and deletes【378066324171672†L172-L200】.
==============================================================
*/

CREATE TABLE oltp.claims_audit (
    audit_id        BIGINT IDENTITY(1,1) PRIMARY KEY,
    claim_id        INT            NULL,
    operation       NVARCHAR(10)   NOT NULL, -- INSERT/UPDATE/DELETE
    changed_at      DATETIME       NOT NULL DEFAULT GETDATE(),
    changed_by      NVARCHAR(128)  NOT NULL DEFAULT SYSTEM_USER,
    old_claim_amount DECIMAL(12,2) NULL,
    new_claim_amount DECIMAL(12,2) NULL,
    old_claim_status NVARCHAR(20)  NULL,
    new_claim_status NVARCHAR(20)  NULL,
    old_diagnosis_code NVARCHAR(20) NULL,
    new_diagnosis_code NVARCHAR(20) NULL
);

CREATE TABLE oltp.payments_audit (
    audit_id         BIGINT IDENTITY(1,1) PRIMARY KEY,
    payment_id       INT            NULL,
    operation        NVARCHAR(10)   NOT NULL,
    changed_at       DATETIME       NOT NULL DEFAULT GETDATE(),
    changed_by       NVARCHAR(128)  NOT NULL DEFAULT SYSTEM_USER,
    old_payment_amount DECIMAL(12,2) NULL,
    new_payment_amount DECIMAL(12,2) NULL,
    old_payment_status NVARCHAR(20)  NULL,
    new_payment_status NVARCHAR(20)  NULL
);

/*
==============================================================
 SECTION 5: OLAP STAR SCHEMA
--------------------------------------------------------------
Dimensional tables (dimensions) are denormalized to make
analytical queries fast and intuitive【914096396318979†L123-L139】. Fact tables
store measures such as claim amounts and counts. Surrogate
keys (IDENTITY) are used instead of natural keys to
ensure stable joins and avoid business key changes.
==============================================================
*/

-- Date dimension: provides calendar attributes for time-based
-- analysis. Pre-populate this table via a stored procedure or
-- ETL process (see sp_populate_dim_date in procedures script).
CREATE TABLE mart.dim_date (
    date_key        INT            NOT NULL PRIMARY KEY,
    calendar_date   DATE           NOT NULL,
    year            INT            NOT NULL,
    quarter         INT            NOT NULL,
    month           INT            NOT NULL,
    day             INT            NOT NULL,
    day_of_week     INT            NOT NULL,
    month_name      NVARCHAR(20)   NOT NULL,
    day_name        NVARCHAR(20)   NOT NULL
);

-- Patient dimension: contains denormalized attributes useful for
-- analytics, such as age and gender. A surrogate key (IDENTITY)
-- is used for easier joins.
CREATE TABLE mart.dim_patient (
    patient_key     INT            IDENTITY(1,1) PRIMARY KEY,
    patient_id      INT            NOT NULL,
    full_name       NVARCHAR(200)  NOT NULL,
    age             INT            NOT NULL,
    gender          CHAR(1)        NOT NULL,
    state           NVARCHAR(50)   NOT NULL,
    risk_score      DECIMAL(5,2)   NULL
);

-- Provider dimension: summarises provider attributes.
CREATE TABLE mart.dim_provider (
    provider_key    INT            IDENTITY(1,1) PRIMARY KEY,
    provider_id     INT            NOT NULL,
    provider_name   NVARCHAR(100)  NOT NULL,
    specialty       NVARCHAR(100)  NOT NULL,
    state           NVARCHAR(50)   NOT NULL
);

-- Procedure dimension: summarises procedure details.
CREATE TABLE mart.dim_procedure (
    procedure_key   INT            IDENTITY(1,1) PRIMARY KEY,
    procedure_code  NVARCHAR(20)   NOT NULL,
    procedure_category NVARCHAR(100) NOT NULL,
    procedure_description NVARCHAR(200) NOT NULL,
    procedure_cost  DECIMAL(12,2) NOT NULL
);

-- Fact table for claims: stores measures and foreign keys to
-- dimensions. Denormalization (e.g., storing diagnosis_code
-- directly) reduces the number of joins required【914096396318979†L123-L139】.
CREATE TABLE mart.fact_claims (
    fact_claim_id   BIGINT IDENTITY(1,1) PRIMARY KEY,
    patient_key     INT            NOT NULL REFERENCES mart.dim_patient(patient_key),
    provider_key    INT            NOT NULL REFERENCES mart.dim_provider(provider_key),
    procedure_key   INT            NOT NULL REFERENCES mart.dim_procedure(procedure_key),
    date_key        INT            NOT NULL REFERENCES mart.dim_date(date_key),
    diagnosis_code  NVARCHAR(20)   NOT NULL,
    claim_amount    DECIMAL(12,2)  NOT NULL,
    payment_amount  DECIMAL(12,2)  NULL,
    claim_count     INT            NOT NULL DEFAULT 1,
    is_high_risk    BIT            NOT NULL DEFAULT 0
);

-- Indexes on fact table to accelerate common analytic queries
CREATE INDEX IX_fact_claims_date ON mart.fact_claims(date_key);
CREATE INDEX IX_fact_claims_provider ON mart.fact_claims(provider_key);
CREATE INDEX IX_fact_claims_patient ON mart.fact_claims(patient_key);

/*
==============================================================
 End of schema.sql
==============================================================
*/