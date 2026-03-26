-- ================================================================
--  File:        reporting_queries.sql
--  Description: Collection of sample reporting queries for the
--               Healthcare Claims Data Pipeline. These queries
--               support operational dashboards and Power BI
--               reports. They illustrate how to leverage the
--               views, functions and fact tables created in
--               this project.
-- ================================================================

/*
==============================================================
 Query 1: Daily Claims Summary
--------------------------------------------------------------
Returns aggregated claim metrics by date. Use this to feed a
calendar or trend visualization. Replace @StartDate and
@EndDate with desired date range.
==============================================================
*/
DECLARE @StartDate DATE = '2025-01-01';
DECLARE @EndDate   DATE = GETDATE();

SELECT
    claim_date,
    COUNT(*) AS total_claims,
    SUM(claim_amount) AS total_claim_amount,
    AVG(claim_amount) AS average_claim_amount,
    SUM(CASE WHEN claim_status = 'Approved' THEN 1 ELSE 0 END) AS approved_count,
    CAST(SUM(CASE WHEN claim_status = 'Approved' THEN 1 ELSE 0 END) AS DECIMAL(10,2)) / NULLIF(COUNT(*),0) AS approval_rate
FROM oltp.claims
WHERE claim_date BETWEEN @StartDate AND @EndDate
GROUP BY claim_date
ORDER BY claim_date;

/*
==============================================================
 Query 2: Provider Performance Ranking
--------------------------------------------------------------
Ranks providers by total claim amount for a given period. This
query supports leaderboards or top N visuals. Adjust
@StartDate and @EndDate as needed.
==============================================================
*/
DECLARE @StartDateProv DATE = '2025-01-01';
DECLARE @EndDateProv   DATE = GETDATE();

SELECT TOP 10
    p.provider_id,
    p.provider_name,
    p.specialty,
    COUNT(c.claim_id) AS total_claims,
    SUM(c.claim_amount) AS total_claim_amount,
    AVG(c.claim_amount) AS average_claim_amount,
    SUM(CASE WHEN c.claim_status = 'Approved' THEN 1 ELSE 0 END) AS approved_claims,
    CAST(SUM(CASE WHEN c.claim_status = 'Approved' THEN 1 ELSE 0 END) AS DECIMAL(10,2)) / NULLIF(COUNT(c.claim_id),0) AS approval_rate,
    SUM(pm.payment_amount) AS total_payments
FROM oltp.providers p
LEFT JOIN oltp.claims c ON p.provider_id = c.provider_id AND c.claim_date BETWEEN @StartDateProv AND @EndDateProv
LEFT JOIN oltp.payments pm ON c.claim_id = pm.claim_id
GROUP BY p.provider_id, p.provider_name, p.specialty
ORDER BY total_claim_amount DESC;

/*
==============================================================
 Query 3: High‑Risk Patients
--------------------------------------------------------------
Lists patients whose risk score exceeds a specified threshold.
Risk scores are calculated using the fn_patient_risk_score
function. Adjust @RiskThreshold to tune the definition of
"high risk".
==============================================================
*/
DECLARE @RiskThreshold DECIMAL(5,2) = 70.0;

SELECT
    pt.patient_id,
    pt.first_name + ' ' + pt.last_name AS full_name,
    dbo.fn_patient_risk_score(pt.patient_id) AS risk_score,
    COUNT(c.claim_id) AS total_claims,
    SUM(c.claim_amount) AS total_claim_amount
FROM oltp.patients pt
JOIN oltp.claims c ON pt.patient_id = c.patient_id
GROUP BY pt.patient_id, pt.first_name, pt.last_name
HAVING dbo.fn_patient_risk_score(pt.patient_id) >= @RiskThreshold
ORDER BY risk_score DESC;

/*
==============================================================
 Query 4: Fraud/Anomaly Detection
--------------------------------------------------------------
Retrieves the largest anomalies detected within the anomaly
results table, ordered by the absolute difference between
observed and expected claim amounts. Use this to feed fraud
investigation workflows.
==============================================================
*/
SELECT TOP 50
    ar.claim_id,
    ar.reason,
    ar.claim_amount,
    ar.expected_amount,
    ar.difference,
    ar.detected_at
FROM mart.anomaly_results ar
ORDER BY ABS(ar.difference) DESC, ar.detected_at DESC;

-- End of reporting queries