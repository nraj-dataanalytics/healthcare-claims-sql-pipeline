# Architecture Overview

The **Healthcare Claims Data Pipeline & Reporting System** is designed to simulate a real‑world enterprise data platform for a health insurance organisation.  Its goal is to ingest raw claims data, cleanse and validate it, persist it in a transactional system, transform it for analytics and expose it to reporting tools.  The architecture embraces best practices in data engineering, including separation of concerns between operational and analytical workloads and the use of logging, auditing and error handling.

## High‑Level Flow

1. **Data Ingestion (Staging Layer)** – Raw claim data arrives as CSV files.  These files are imported into a `staging` schema (`staging.staging_claims`) using `BULK INSERT` or an external ETL tool.  The staging table matches the structure of the incoming files but does not enforce constraints.

2. **ETL Process (OLTP Layer)** – The stored procedure `sp_load_claims_data` reads from the staging table, performs data quality checks and inserts valid rows into the normalized **OLTP** tables (`oltp.patients`, `oltp.providers`, `oltp.procedures`, `oltp.claims`, `oltp.payments`).  Invalid rows are logged to `staging.etl_errors` and summary statistics are written to `staging.etl_log`.  Business rules such as positive claim amounts are enforced by triggers (see `trg_validate_claim_amount`).  Audit triggers write before/after images of changed records to `claims_audit` and `payments_audit` for compliance【378066324171672†L172-L204】.

3. **Dimensional Modelling (OLAP Layer)** – For analytics, data is transformed into a **star schema** in the `mart` schema.  A star schema consists of a central fact table linked to denormalized dimension tables, enabling efficient analytical queries【914096396318979†L123-L139】.  The procedure `sp_populate_dim_date` populates the date dimension; `sp_load_to_mart` merges new members into dimensions and inserts facts into `mart.fact_claims`.  Surrogate keys are used in dimensions for stability.  Dimensional modelling sacrifices normalization for query performance, which is appropriate for OLAP workloads【766509897637094†L33-L66】.

4. **Reporting & Analytics** – Views such as `mart.vw_claim_summary`, `mart.vw_provider_performance` and `mart.vw_patient_history` provide curated datasets for self‑service reporting.  The procedure `sp_generate_daily_report` persists daily aggregates in `mart.daily_claims_report`.  `sp_detect_anomalies` implements simple fraud detection logic, storing outliers in `mart.anomaly_results`.  Analysts can query the `mart` schema or build dashboards in Power BI against these views and fact tables.

## Textual Architecture Diagram

```
┌──────────────────────┐       ┌──────────────────────┐
│   Raw CSV Files      │       │   Reference Tables   │
│  (Claims, Patients)  │       │ (Providers, Procedures) │
└──────────┬───────────┘       └──────────────────────┘
           │
           ▼
┌──────────────────────────────┐
│      Staging Layer           │
│  staging.staging_claims      │
└──────────┬───────────┬───────┘
           │           │
           │           └──────────────┐
           ▼                          │
┌──────────────────────────────┐      │
│       ETL Process            │      │
│ (sp_load_claims_data)        │      │
└──────────┬───────────┬───────┘      │
           │           │              │
           ▼           ▼              │
┌──────────────────┐  ┌──────────────────┐
│   OLTP Tables    │  │  ETL Logs/Errors│
│ oltp.claims      │  │ staging.etl_log │
│ oltp.payments    │  │ staging.etl_errors│
└──────────┬───────────┴─────────────────┘
           │
           ▼
┌──────────────────────────────┐
│    OLAP Population           │
│  (sp_populate_dim_date,      │
│   sp_load_to_mart)           │
└──────────┬───────────┬───────┘
           │           │
           ▼           ▼
┌──────────────────┐  ┌──────────────────┐
│ Dimension Tables │  │ Fact Table       │
│ mart.dim_date    │  │ mart.fact_claims │
│ mart.dim_patient │  └──────────────────┘
│ mart.dim_provider│
│ mart.dim_procedure│
└──────────┬───────────┘
           │
           ▼
┌──────────────────────────────┐
│    Reporting & Analytics     │
│ Views, Reports, Anomalies    │
└──────────────────────────────┘
```

## OLTP vs OLAP Design Rationale

The project deliberately implements both normalized and denormalized models to mirror real systems:

* **OLTP layer** – Optimized for transaction processing. Tables are normalized to 3NF, eliminating redundancy and supporting ACID properties. This design ensures efficient inserts and updates while preventing anomalies【766509897637094†L33-L66】.

* **OLAP layer** – Optimized for analysis. Data is denormalized into a star schema with a central fact table and surrounding dimensions. Denormalization reduces join complexity and accelerates read‑intensive analytical queries【914096396318979†L123-L139】, albeit at the cost of some duplication. A clear separation between operational and analytical workloads prevents heavy reporting queries from degrading transactional performance【766509897637094†L64-L66】.

## Error Handling and Audit Logging

Robust pipelines require transparency and traceability. The ETL process logs the number of rows loaded and failed into `staging.etl_log`. Any row that violates basic validity checks is written to `staging.etl_errors` with a descriptive message. Triggers on `oltp.claims` and `oltp.payments` enforce business rules (e.g., positive claim amounts) and capture before/after images for auditing【378066324171672†L193-L251】.

## Performance Considerations

Indexes on foreign keys and date columns accelerate common join patterns and range queries in both OLTP and OLAP layers. Surrogate keys in dimensions simplify joins and avoid the risk of business key changes. Aggregated views further reduce query cost for dashboards.