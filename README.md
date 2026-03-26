# Healthcare Claims Data Pipeline & Reporting System

## Project Overview

This repository contains a complete, production‑oriented SQL project that models the **end‑to‑end lifecycle of healthcare claims data**.  It is designed to showcase advanced T‑SQL skills, data modeling expertise, ETL pipeline design and reporting capabilities suitable for a **Senior SQL Analyst / Report Developer** role.  The system simulates how a health insurance company ingests raw claims files, cleans and transforms them, enforces business rules, loads them into transactional tables, repackages them into a dimensional model and exposes high‑value analytics and reports.  The database objects are designed for Microsoft SQL Server but follow ANSI‑compliant patterns that can be adapted to other platforms.

### Business Problem

Health insurers receive large volumes of claims from hospitals and physicians.  These claims must be **validated**, **loaded into an operational system**, **transformed** for analysis and **reported** to drive decisions.  Without a robust pipeline, the organisation risks data quality issues, slow query performance and inability to detect fraud or high‑risk patients.  This project provides a realistic solution to this problem, demonstrating how to:

* Build a **normalized OLTP schema** to store clean, validated claims data.
* Design a **dimensional star schema** for fast analytical queries【914096396318979†L123-L139】.
* Implement an **ETL pipeline** with error handling, auditing and logging.
* Create **views, stored procedures, functions and triggers** that encapsulate business logic.
* Perform **risk scoring and anomaly detection** to flag high‑risk patients and potential fraud【307608889159114†L60-L74】.
* Optimize performance with indexing and incremental loads.

### High‑Level Architecture

The system is divided into three layers:

1. **Staging Layer** – Raw CSV files containing claims, patients, providers and procedures are loaded into a staging table.  This layer does not enforce constraints and acts as a buffer for incoming data.

2. **OLTP Layer** – Normalized tables (`patients`, `providers`, `procedures`, `claims`, `payments`) store the cleansed data.  Normalization up to third normal form reduces redundancy and supports high‑volume transactions【766509897637094†L33-L66】.  Business rules such as positive claim amounts are enforced by triggers and stored procedures.  Audit tables capture before/after images of changes using DML triggers【378066324171672†L193-L251】.

3. **OLAP Layer** – A star schema is implemented for analytics.  The central fact table (`fact_claims`) records claims measures and is surrounded by dimension tables (`dim_patient`, `dim_provider`, `dim_procedure`, `dim_date`).  Denormalization reduces join complexity and improves query performance【914096396318979†L123-L139】.  This separation ensures that heavy analytical queries do not impact transactional operations【766509897637094†L33-L66】.

An ETL pipeline orchestrates the flow between these layers.  The architecture is documented in detail in [`docs/architecture.md`](docs/architecture.md) and includes a textual diagram of the data flow.

## Data Modeling

### OLTP Schema

The normalized schema is defined in [`sql/schema.sql`](sql/schema.sql).  Key tables include:

| Table | Purpose |
|------|---------|
| `oltp.patients` | Stores demographic and contact information for each patient. |
| `oltp.providers` | Contains provider identifiers, names, specialties and location details. |
| `oltp.procedures` | Holds procedure codes, descriptions, categories and base costs. |
| `oltp.claims` | Links patients, providers and procedures to record individual claims; includes date, amount, status and diagnosis codes.  A trigger prevents negative amounts. |
| `oltp.payments` | Tracks payments issued against claims, supporting multiple payments per claim. |

The schema enforces primary and foreign keys to maintain referential integrity and applies normalization to eliminate redundancy【766509897637094†L33-L66】.  Audit tables and a logging table capture ETL statistics and errors.

### OLAP Schema (Star)

The analytical model is defined in the `mart` schema.  A star schema is used because it places a **central fact table** (`mart.fact_claims`) at the centre of multiple **dimension tables**, which improves query performance and simplifies reporting【914096396318979†L123-L139】.  Each dimension has a surrogate key to protect against changes to the business keys and to accelerate joins.  Measures stored in the fact table include claim amount, payment amount, claim count and a high‑risk flag.  The star schema is populated by stored procedures that perform incremental loads.

For a detailed data dictionary, see [`docs/data_model.md`](docs/data_model.md).

## ETL Pipeline

The pipeline is orchestrated by the SQL script [`sql/etl_pipeline.sql`](sql/etl_pipeline.sql) and associated stored procedures.  The high‑level steps are:

1. **Load raw files** into the staging table via `BULK INSERT` or your preferred ETL tool.
2. **Execute `sp_load_claims_data`** to cleanse the staging data, enforce business rules, insert valid records into OLTP tables and log errors to `staging.etl_errors`.  Summary statistics are written to `staging.etl_log`.
3. **Populate the date dimension** using `sp_populate_dim_date`, which generates a calendar of dates and attributes for analytics.
4. **Load or update dimension tables and the fact table** via `sp_load_to_mart`.  This procedure performs incremental upserts on dimensions and inserts new facts using `MERGE`.
5. **Generate daily aggregates** with `sp_generate_daily_report`.  Results are stored in `mart.daily_claims_report`.
6. **Detect anomalies** using `sp_detect_anomalies`, which applies statistical thresholds to identify potential fraud or unusual claims.  Results are written to `mart.anomaly_results`.

The ETL process includes error handling, transactional control and logging so that each run can be audited and rerun if necessary.

## Business Logic & SQL Components

To encapsulate complex logic, the project defines numerous database objects:

* **Stored Procedures** – `sp_load_claims_data`, `sp_generate_daily_report`, `sp_detect_anomalies`, `sp_populate_dim_date`, `sp_load_to_mart`.  Each procedure is parameterized, uses transactions and performs robust error handling.
* **Views** – `vw_claim_summary`, `vw_provider_performance` and `vw_patient_history` provide curated datasets for analysts and Power BI dashboards.
* **Functions** – `fn_calculate_claim_cost` derives costs based on procedure and quantity; `fn_patient_risk_score` computes a simple risk score considering patient age and claim counts.  Risk scoring is inspired by risk adjustment methods used in healthcare analytics where demographic and clinical indicators are combined into a score【307608889159114†L60-L74】.
* **Triggers** – `trg_validate_claim_amount` rejects negative or unrealistic claim amounts and `trg_claims_audit` / `trg_payments_audit` capture before/after states of data changes in audit tables.  SQL Server’s `INSERTED` and `DELETED` pseudo‑tables are leveraged to record old and new values in the audit tables【378066324171672†L193-L251】.

Each component is thoroughly documented in the corresponding SQL file under the `sql` directory.  Clear comments and professional naming conventions make the scripts easy to understand and modify.

## Performance Optimization

Indexes are created on foreign keys, date columns and commonly queried fields to accelerate joins and range queries.  The ETL procedures use **set‑based operations** and `MERGE` statements for incremental loads.  Views aggregate data to reduce query complexity for dashboards.  By separating the OLTP and OLAP layers, long‑running analytical queries do not impact transactional performance【766509897637094†L33-L66】.

## How to Run This Project

1. **Create a database** in SQL Server (or a compatible RDBMS) and run `sql/schema.sql` to create all schemas, tables, views, triggers and functions.
2. **Load reference data** by importing the CSV files in `data/` (patients, providers, procedures and sample claims) into the `staging.staging_claims` table.  You can adjust the file paths in the `BULK INSERT` statements or use SSIS/ADF as appropriate.
3. **Execute the ETL pipeline** by running `sql/etl_pipeline.sql`.  This script truncates staging, calls the stored procedures in order and logs the outcome.
4. **Explore the data** by querying the views (`mart.vw_claim_summary`, etc.) or the fact and dimension tables directly.  Sample reporting queries are provided in `sql/reporting_queries.sql`.
5. **Customize** – The procedures are modular.  You can extend the risk scoring logic, add new dimensions or facts, or integrate the pipeline with your preferred ETL tool.

## Repository Structure

```
healthcare-claims-sql-pipeline/
├── sql/                  # All SQL scripts
│   ├── schema.sql        # Creates schemas, tables, constraints and indexes
│   ├── etl_pipeline.sql  # Orchestrates the ETL workflow
│   ├── stored_procedures.sql # Defines stored procedures
│   ├── views.sql         # Defines reporting views
│   ├── functions.sql     # Scalar and table‑valued functions
│   ├── triggers.sql      # DML triggers for business rules and auditing
│   └── reporting_queries.sql # Example queries for Power BI and reports
├── data/                 # Sample data files
│   ├── patients.csv
│   ├── providers.csv
│   ├── procedures.csv
│   ├── payments.csv (optional)
│   └── sample_claims.csv
├── docs/                 # Supplementary documentation
│   ├── architecture.md   # Architecture description and diagram
│   └── data_model.md     # Detailed data dictionary
└── README.md             # You are here
```

## Business Impact

This project demonstrates how a data engineer can transform raw healthcare claims into **actionable insights**.  By adhering to best practices in data modeling and ETL design, the pipeline ensures data quality and performance.  The risk scoring and anomaly detection features illustrate how analytics can support **population health management** and **fraud prevention**【307608889159114†L60-L74】.  The star schema facilitates rapid, intuitive reporting while the normalized OLTP layer maintains transactional integrity.

Use this project as a template for your own healthcare analytics initiatives or as a showcase of your SQL proficiency in a professional portfolio.
