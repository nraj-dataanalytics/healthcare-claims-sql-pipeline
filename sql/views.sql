-- ================================================================
--  File:        views.sql
--  Description: Creates analytical and summary views on top of the
--               OLTP tables. Views encapsulate common query
--               patterns for reporting tools and reduce the
--               complexity of ad hoc analysis.
-- ================================================================

/*
==============================================================
 View: vw_claim_summary
--------------------------------------------------------------
Provides a daily summary of claim volume and value. Includes
counts of claims by status and basic statistics. Intended to
feed dashboards or daily operational reports.
==============================================================
*/
GO
CREATE OR ALTER VIEW mart.vw_claim_summary
AS
SELECT
    c.claim_date,
    COUNT(*) AS total_claims,
    SUM(c.claim_amount) AS total_claim_amount,
    AVG(c.claim_amount) AS average_claim_amount,
    SUM(CASE WHEN c.claim_status = 'Approved' THEN 1 ELSE 0 END) AS approved_count,
    SUM(CASE WHEN c.claim_status = 'Rejected' THEN 1 ELSE 0 END) AS rejected_count,
    SUM(CASE WHEN c.claim_status = 'Pending' THEN 1 ELSE 0 END) AS pending_count,
    SUM(CASE WHEN c.claim_status = 'Submitted' THEN 1 ELSE 0 END) AS submitted_count
FROM oltp.claims AS c
GROUP BY c.claim_date;

/*
==============================================================
 View: vw_provider_performance
--------------------------------------------------------------
Aggregates claim and payment information by provider. Calculates
the number of claims submitted, total and average claim
amounts, total payments received, approval rate and average
payment delay in days. Useful for identifying high performing
and underperforming providers.
==============================================================
*/
GO
CREATE OR ALTER VIEW mart.vw_provider_performance
AS
SELECT
    p.provider_id,
    p.provider_name,
    p.specialty,
    COUNT(c.claim_id) AS total_claims,
    SUM(c.claim_amount) AS total_claim_amount,
    AVG(c.claim_amount) AS average_claim_amount,
    SUM(CASE WHEN c.claim_status = 'Approved' THEN 1 ELSE 0 END) AS approved_claims,
    CAST(SUM(CASE WHEN c.claim_status = 'Approved' THEN 1 ELSE 0 END) AS DECIMAL(10,2)) / NULLIF(COUNT(c.claim_id),0) AS approval_rate,
    SUM(pm.payment_amount) AS total_payments,
    AVG(DATEDIFF(day, c.claim_date, pm.payment_date)) AS avg_days_to_payment
FROM oltp.providers p
LEFT JOIN oltp.claims c
    ON p.provider_id = c.provider_id
LEFT JOIN oltp.payments pm
    ON c.claim_id = pm.claim_id
GROUP BY p.provider_id, p.provider_name, p.specialty;

/*
==============================================================
 View: vw_patient_history
--------------------------------------------------------------
Summarises historical claim activity for each patient. Joins
patients to claims and payments and invokes the risk score
function to compute relative risk. Includes aggregate
statistics such as claim count, total claim amount and last
claim date. Suitable for reporting or feeding a risk scoring
model.
==============================================================
*/
GO
CREATE OR ALTER VIEW mart.vw_patient_history
AS
SELECT
    pt.patient_id,
    pt.first_name + ' ' + pt.last_name AS full_name,
    COUNT(c.claim_id) AS total_claims,
    SUM(c.claim_amount) AS total_claim_amount,
    AVG(c.claim_amount) AS average_claim_amount,
    MAX(c.claim_date) AS last_claim_date,
    dbo.fn_patient_risk_score(pt.patient_id) AS risk_score,
    SUM(pm.payment_amount) AS total_payments
FROM oltp.patients pt
LEFT JOIN oltp.claims c
    ON pt.patient_id = c.patient_id
LEFT JOIN oltp.payments pm
    ON c.claim_id = pm.claim_id
GROUP BY pt.patient_id, pt.first_name, pt.last_name;

/*
==============================================================
 End of views.sql
==============================================================
*/