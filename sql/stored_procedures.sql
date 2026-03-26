-- ================================================================
--  File:        stored_procedures.sql
--  Description: Defines stored procedures for the Healthcare
--               Claims Data Pipeline. Procedures encapsulate
--               ETL logic, reporting generation and anomaly
--               detection. Modular design allows reuse and
--               easier maintenance.
-- ================================================================

/*
==============================================================
 Procedure: sp_load_claims_data
--------------------------------------------------------------
Simulates an ETL load from the staging table into the OLTP
tables. Performs basic data cleansing, deduplication and
error handling. Logs the outcome in the etl_log table and
writes any row‑level errors to the etl_errors table. After
loading transactional tables, this procedure can optionally
populate dimension and fact tables via additional steps.
==============================================================
*/
GO
CREATE OR ALTER PROCEDURE dbo.sp_load_claims_data
AS
BEGIN
    SET NOCOUNT ON;

    DECLARE @start_time DATETIME = GETDATE();
    DECLARE @rows_loaded INT = 0;
    DECLARE @rows_failed INT = 0;
    DECLARE @message NVARCHAR(4000) = '';

    BEGIN TRY
        BEGIN TRANSACTION;

        -- Remove any temporary table that might exist for error capture
        IF OBJECT_ID('tempdb..#error_rows') IS NOT NULL
            DROP TABLE #error_rows;
        
        CREATE TABLE #error_rows (
            claim_id INT,
            error_message NVARCHAR(4000)
        );

        -- Insert valid records into the claims table while
        -- capturing any errors that might occur.
        INSERT INTO oltp.claims (claim_id, patient_id, provider_id, procedure_code, claim_date, claim_amount, diagnosis_code, claim_status, created_at, updated_at)
        SELECT
            s.claim_id,
            s.patient_id,
            s.provider_id,
            s.procedure_code,
            s.claim_date,
            s.claim_amount,
            s.diagnosis_code,
            ISNULL(s.claim_status,'Submitted') AS claim_status,
            ISNULL(s.created_at, GETDATE()),
            ISNULL(s.updated_at, GETDATE())
        FROM staging.staging_claims s
        WHERE
            -- Ensure mandatory fields are present
            s.claim_id IS NOT NULL
            AND s.patient_id IS NOT NULL
            AND s.provider_id IS NOT NULL
            AND s.procedure_code IS NOT NULL
            AND s.claim_date IS NOT NULL
            AND s.claim_amount IS NOT NULL
            AND s.claim_amount > 0
            -- Avoid duplicate claim IDs
            AND NOT EXISTS (
                SELECT 1 FROM oltp.claims c WHERE c.claim_id = s.claim_id
            );

        SET @rows_loaded = @@ROWCOUNT;

        -- Capture rows that failed validation
        INSERT INTO #error_rows (claim_id, error_message)
        SELECT
            s.claim_id,
            CONCAT('Missing or invalid required fields. ',
                   CASE WHEN s.claim_id IS NULL THEN 'claim_id ' ELSE '' END,
                   CASE WHEN s.patient_id IS NULL THEN 'patient_id ' ELSE '' END,
                   CASE WHEN s.provider_id IS NULL THEN 'provider_id ' ELSE '' END,
                   CASE WHEN s.procedure_code IS NULL THEN 'procedure_code ' ELSE '' END,
                   CASE WHEN s.claim_date IS NULL THEN 'claim_date ' ELSE '' END,
                   CASE WHEN s.claim_amount IS NULL OR s.claim_amount <= 0 THEN 'claim_amount ' ELSE '' END)
        FROM staging.staging_claims s
        WHERE
            (s.claim_id IS NULL
            OR s.patient_id IS NULL
            OR s.provider_id IS NULL
            OR s.procedure_code IS NULL
            OR s.claim_date IS NULL
            OR s.claim_amount IS NULL
            OR s.claim_amount <= 0)
            AND NOT EXISTS (
                SELECT 1 FROM oltp.claims c WHERE c.claim_id = s.claim_id
            );

        SET @rows_failed = @rows_failed + (SELECT COUNT(*) FROM #error_rows);

        -- Log row errors
        INSERT INTO staging.etl_errors(run_date, process_name, claim_id, error_message, error_time)
        SELECT GETDATE(), 'sp_load_claims_data', claim_id, error_message, GETDATE()
        FROM #error_rows;

        -- Insert payment data for records that contain payment information. In
        -- this simulation staging_claims does not include payment fields, but
        -- if they did, you would insert into oltp.payments here. Payment
        -- data is generated outside the procedure in this demo.

        COMMIT TRANSACTION;
        SET @message = CONCAT(@message, 'Loaded ', @rows_loaded, ' rows successfully.');
    END TRY
    BEGIN CATCH
        ROLLBACK TRANSACTION;
        SET @rows_failed = @rows_failed + 1;
        SET @message = CONCAT(@message, ' Error: ', ERROR_MESSAGE());
    END CATCH;

    -- Log high‑level ETL run result
    INSERT INTO staging.etl_log(run_date, process_name, rows_loaded, rows_failed, status, message, start_time, end_time)
    VALUES (GETDATE(), 'sp_load_claims_data', @rows_loaded, @rows_failed,
            CASE WHEN @rows_failed = 0 THEN 'SUCCESS' ELSE 'FAILED' END,
            @message, @start_time, GETDATE());
END;
GO

/*
==============================================================
 Procedure: sp_generate_daily_report
--------------------------------------------------------------
Generates and persists a daily claims summary for a given
date. Creates the reporting table on first execution and
inserts aggregated metrics. This table can be used to power
dashboards without executing expensive aggregations on the fly.
==============================================================
*/
GO
CREATE OR ALTER PROCEDURE dbo.sp_generate_daily_report
    @ReportDate DATE
AS
BEGIN
    SET NOCOUNT ON;

    -- Create table for daily reports if it does not exist
    IF OBJECT_ID('mart.daily_claims_report') IS NULL
    BEGIN
        CREATE TABLE mart.daily_claims_report (
            report_date        DATE           NOT NULL PRIMARY KEY,
            total_claims       INT            NOT NULL,
            total_claim_amount DECIMAL(18,2)  NOT NULL,
            average_claim_amount DECIMAL(18,2)  NOT NULL,
            approved_count     INT            NOT NULL,
            rejected_count     INT            NOT NULL,
            pending_count      INT            NOT NULL,
            submitted_count    INT            NOT NULL
        );
    END;

    -- Aggregate metrics for the date
    DECLARE @exists BIT = 0;
    SELECT @exists = 1 FROM mart.daily_claims_report WHERE report_date = @ReportDate;

    IF @exists = 1
    BEGIN
        -- Remove existing record to allow refresh
        DELETE FROM mart.daily_claims_report WHERE report_date = @ReportDate;
    END;

    INSERT INTO mart.daily_claims_report
    SELECT
        @ReportDate,
        COUNT(*) AS total_claims,
        SUM(claim_amount) AS total_claim_amount,
        AVG(claim_amount) AS average_claim_amount,
        SUM(CASE WHEN claim_status = 'Approved' THEN 1 ELSE 0 END) AS approved_count,
        SUM(CASE WHEN claim_status = 'Rejected' THEN 1 ELSE 0 END) AS rejected_count,
        SUM(CASE WHEN claim_status = 'Pending' THEN 1 ELSE 0 END) AS pending_count,
        SUM(CASE WHEN claim_status = 'Submitted' THEN 1 ELSE 0 END) AS submitted_count
    FROM oltp.claims
    WHERE claim_date = @ReportDate;
END;
GO

/*
==============================================================
 Procedure: sp_detect_anomalies
--------------------------------------------------------------
Scans claims within a date range to identify potential
anomalies. A claim is flagged if its amount exceeds a
threshold relative to its procedure cost or lies beyond
three standard deviations of the mean for its procedure. The
results are stored in an anomalies table. This procedure
illustrates how to operationalize simple fraud detection logic
inside the database.
==============================================================
*/
GO
CREATE OR ALTER PROCEDURE dbo.sp_detect_anomalies
    @StartDate DATE,
    @EndDate   DATE
AS
BEGIN
    SET NOCOUNT ON;

    -- Create anomalies table if not exists
    IF OBJECT_ID('mart.anomaly_results') IS NULL
    BEGIN
        CREATE TABLE mart.anomaly_results (
            anomaly_id    BIGINT IDENTITY(1,1) PRIMARY KEY,
            claim_id      INT            NOT NULL,
            reason        NVARCHAR(200)  NOT NULL,
            claim_amount  DECIMAL(18,2)  NOT NULL,
            expected_amount DECIMAL(18,2) NOT NULL,
            difference    DECIMAL(18,2)  NOT NULL,
            detected_at   DATETIME       NOT NULL DEFAULT GETDATE()
        );
    END;

    -- Remove previous results for overlapping date range to avoid duplicates
    DELETE ar
    FROM mart.anomaly_results ar
    JOIN oltp.claims c ON ar.claim_id = c.claim_id
    WHERE c.claim_date BETWEEN @StartDate AND @EndDate;

    -- Insert anomalies based on comparison to procedure cost
    INSERT INTO mart.anomaly_results (claim_id, reason, claim_amount, expected_amount, difference)
    SELECT
        c.claim_id,
        'Amount exceeds 2x procedure cost' AS reason,
        c.claim_amount,
        p.procedure_cost,
        c.claim_amount - p.procedure_cost
    FROM oltp.claims c
    JOIN oltp.procedures p
        ON c.procedure_code = p.procedure_code
    WHERE c.claim_date BETWEEN @StartDate AND @EndDate
        AND c.claim_amount > p.procedure_cost * 2;

    -- Insert anomalies based on z‑score (three standard deviations above mean for each procedure)
    ;WITH stats AS (
        SELECT
            c.procedure_code,
            AVG(CAST(c.claim_amount AS FLOAT)) AS mean_amount,
            STDEV(CAST(c.claim_amount AS FLOAT)) AS std_amount
        FROM oltp.claims c
        WHERE c.claim_date BETWEEN @StartDate AND @EndDate
        GROUP BY c.procedure_code
    )
    INSERT INTO mart.anomaly_results (claim_id, reason, claim_amount, expected_amount, difference)
    SELECT
        c.claim_id,
        'Amount exceeds mean + 3*std' AS reason,
        c.claim_amount,
        s.mean_amount + (3 * s.std_amount),
        c.claim_amount - (s.mean_amount + (3 * s.std_amount))
    FROM oltp.claims c
    JOIN stats s ON c.procedure_code = s.procedure_code
    WHERE c.claim_date BETWEEN @StartDate AND @EndDate
        AND c.claim_amount > s.mean_amount + (3 * s.std_amount);
END;
GO

/*
==============================================================
 Procedure: sp_populate_dim_date
--------------------------------------------------------------
Populates the mart.dim_date table for a given date range. This
helper procedure should be run once when setting up the
warehouse and as needed to extend the date dimension. It
computes calendar attributes for each day in the interval.
==============================================================
*/
GO
CREATE OR ALTER PROCEDURE dbo.sp_populate_dim_date
    @StartDate DATE,
    @EndDate   DATE
AS
BEGIN
    SET NOCOUNT ON;

    DECLARE @currentDate DATE = @StartDate;
    WHILE @currentDate <= @EndDate
    BEGIN
        IF NOT EXISTS (SELECT 1 FROM mart.dim_date WHERE calendar_date = @currentDate)
        BEGIN
            INSERT INTO mart.dim_date (
                date_key,
                calendar_date,
                year,
                quarter,
                month,
                day,
                day_of_week,
                month_name,
                day_name
            )
            VALUES (
                CONVERT(INT, CONVERT(CHAR(8), @currentDate, 112)),
                @currentDate,
                DATEPART(year, @currentDate),
                DATEPART(quarter, @currentDate),
                DATEPART(month, @currentDate),
                DATEPART(day, @currentDate),
                DATEPART(weekday, @currentDate),
                DATENAME(month, @currentDate),
                DATENAME(weekday, @currentDate)
            );
        END;
        SET @currentDate = DATEADD(day, 1, @currentDate);
    END;
END;
GO

/*
==============================================================
 Procedure: sp_load_to_mart
--------------------------------------------------------------
Transforms data from the OLTP layer into the star schema. This
procedure performs incremental population of dimensions and
fact table. It assumes dim_date has been populated. Surrogate
keys are generated automatically via identity columns in the
dimension tables. New dimension members are added on the fly
using MERGE statements.
==============================================================
*/
GO
CREATE OR ALTER PROCEDURE dbo.sp_load_to_mart
    @StartDate DATE,
    @EndDate   DATE
AS
BEGIN
    SET NOCOUNT ON;

    -- Load/Update dim_patient
    MERGE mart.dim_patient AS target
    USING (
        SELECT DISTINCT p.patient_id, p.first_name + ' ' + p.last_name AS full_name,
               DATEDIFF(year, p.date_of_birth, GETDATE()) AS age,
               p.gender,
               p.state,
               dbo.fn_patient_risk_score(p.patient_id) AS risk_score
        FROM oltp.patients p
        JOIN oltp.claims c ON p.patient_id = c.patient_id
        WHERE c.claim_date BETWEEN @StartDate AND @EndDate
    ) AS source
    ON target.patient_id = source.patient_id
    WHEN NOT MATCHED BY TARGET THEN
        INSERT (patient_id, full_name, age, gender, state, risk_score)
        VALUES (source.patient_id, source.full_name, source.age, source.gender, source.state, source.risk_score)
    WHEN MATCHED THEN
        UPDATE SET
            full_name = source.full_name,
            age = source.age,
            gender = source.gender,
            state = source.state,
            risk_score = source.risk_score;

    -- Load/Update dim_provider
    MERGE mart.dim_provider AS target
    USING (
        SELECT DISTINCT prov.provider_id, prov.provider_name, prov.specialty, prov.state
        FROM oltp.providers prov
        JOIN oltp.claims c ON prov.provider_id = c.provider_id
        WHERE c.claim_date BETWEEN @StartDate AND @EndDate
    ) AS source
    ON target.provider_id = source.provider_id
    WHEN NOT MATCHED BY TARGET THEN
        INSERT (provider_id, provider_name, specialty, state)
        VALUES (source.provider_id, source.provider_name, source.specialty, source.state)
    WHEN MATCHED THEN
        UPDATE SET
            provider_name = source.provider_name,
            specialty = source.specialty,
            state = source.state;

    -- Load/Update dim_procedure
    MERGE mart.dim_procedure AS target
    USING (
        SELECT DISTINCT pr.procedure_code, pr.procedure_category, pr.procedure_description, pr.procedure_cost
        FROM oltp.procedures pr
        JOIN oltp.claims c ON pr.procedure_code = c.procedure_code
        WHERE c.claim_date BETWEEN @StartDate AND @EndDate
    ) AS source
    ON target.procedure_code = source.procedure_code
    WHEN NOT MATCHED BY TARGET THEN
        INSERT (procedure_code, procedure_category, procedure_description, procedure_cost)
        VALUES (source.procedure_code, source.procedure_category, source.procedure_description, source.procedure_cost)
    WHEN MATCHED THEN
        UPDATE SET
            procedure_category = source.procedure_category,
            procedure_description = source.procedure_description,
            procedure_cost = source.procedure_cost;

    -- Insert into fact_claims
    INSERT INTO mart.fact_claims (
        patient_key, provider_key, procedure_key, date_key,
        diagnosis_code, claim_amount, payment_amount, claim_count, is_high_risk
    )
    SELECT
        dp.patient_key,
        dr.provider_key,
        dpr.procedure_key,
        dd.date_key,
        c.diagnosis_code,
        c.claim_amount,
        ISNULL(pm.payment_amount, 0),
        1 AS claim_count,
        CASE WHEN dbo.fn_patient_risk_score(c.patient_id) > 70 THEN 1 ELSE 0 END AS is_high_risk
    FROM oltp.claims c
    JOIN oltp.patients p ON c.patient_id = p.patient_id
    JOIN oltp.providers prov ON c.provider_id = prov.provider_id
    JOIN oltp.procedures pr ON c.procedure_code = pr.procedure_code
    JOIN mart.dim_patient dp ON dp.patient_id = p.patient_id
    JOIN mart.dim_provider dr ON dr.provider_id = prov.provider_id
    JOIN mart.dim_procedure dpr ON dpr.procedure_code = pr.procedure_code
    JOIN mart.dim_date dd ON dd.calendar_date = c.claim_date
    LEFT JOIN (
        SELECT claim_id, SUM(payment_amount) AS payment_amount
        FROM oltp.payments
        GROUP BY claim_id
    ) pm ON pm.claim_id = c.claim_id
    WHERE c.claim_date BETWEEN @StartDate AND @EndDate;
END;
GO

/*
==============================================================
 End of stored_procedures.sql
==============================================================
*/