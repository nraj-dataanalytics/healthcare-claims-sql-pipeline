-- ================================================================
--  File:        etl_pipeline.sql
--  Description: Simulates a full ETL pipeline for the Healthcare
--               Claims Data Pipeline & Reporting System. This
--               script demonstrates how to load raw CSV data
--               into the staging area, cleanse and load it
--               into the OLTP schema, populate the date
--               dimension, transform data into the star
--               schema, and generate reports and anomaly
--               detection outputs.
--
--  Usage:
--    1. Update the file path in the BULK INSERT command to
--       point to your raw claims CSV file (sample_claims.csv).
--    2. Execute this script in SQL Server Management Studio or
--       via sqlcmd. It is idempotent and can be rerun as
--       needed.
-- ================================================================

-- Step 1: Clear staging table before loading new batch
TRUNCATE TABLE staging.staging_claims;

-- Step 2: Load raw CSV data into staging table. Update the
--        DATA_SOURCE and FILE format as required for your
--        environment. The SAMPLE below uses BULK INSERT to
--        import data from a local path. Ensure the SQL Server
--        service account has access to this path.
--
-- BULK INSERT staging.staging_claims
-- FROM 'C:\path\to\sample_claims.csv'
-- WITH (
--     FORMAT = 'CSV',
--     FIRSTROW = 2,
--     FIELDTERMINATOR = ',',
--     ROWTERMINATOR = '\n',
--     TABLOCK
-- );

-- For demonstration purposes, we assume staging data is already
-- populated via external tools. If you are using SQL Server
-- 2019 or later, you can also use OPENROWSET(BULK ...) to
-- ingest data.

-- Step 3: Run the ETL load into the OLTP tables
EXEC dbo.sp_load_claims_data;

-- Step 4: Populate the date dimension (if not already populated)
-- Provide a sufficiently wide date range covering all claim
-- dates in the data set. Dates before or after the data set
-- will be created to accommodate future loads.
EXEC dbo.sp_populate_dim_date
    @StartDate = '2025-01-01',
    @EndDate   = '2026-12-31';

-- Step 5: Transform data from OLTP tables into the star schema
-- Provide the date range of claims to load. Incremental
-- executions should specify only new dates to avoid duplicate
-- fact rows.
EXEC dbo.sp_load_to_mart
    @StartDate = '2025-01-01',
    @EndDate   = '2026-03-24';

-- Step 6: Generate daily report for current date (example)
EXEC dbo.sp_generate_daily_report
    @ReportDate = CONVERT(DATE, GETDATE());

-- Step 7: Detect anomalies in the most recent quarter
EXEC dbo.sp_detect_anomalies
    @StartDate = DATEADD(quarter, -1, GETDATE()),
    @EndDate   = GETDATE();

-- End of pipeline script