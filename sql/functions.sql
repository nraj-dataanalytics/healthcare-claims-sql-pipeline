-- ================================================================
--  File:        functions.sql
--  Description: Defines user‑defined functions used by the
--               Healthcare Claims Data Pipeline. Functions
--               encapsulate reusable logic for computing claim
--               costs and patient risk scores.
-- ================================================================

/*
==============================================================
 Function: fn_calculate_claim_cost
--------------------------------------------------------------
Returns the total cost for a given procedure code and
quantity. Looks up the base cost from oltp.procedures and
multiplies by the supplied quantity. If the procedure code
cannot be found, NULL is returned.
==============================================================
*/
GO
CREATE OR ALTER FUNCTION dbo.fn_calculate_claim_cost (
    @ProcedureCode NVARCHAR(20),
    @Quantity      INT = 1
)
RETURNS DECIMAL(18,2)
AS
BEGIN
    DECLARE @Cost DECIMAL(18,2);
    SELECT @Cost = procedure_cost
    FROM oltp.procedures
    WHERE procedure_code = @ProcedureCode;
    
    IF @Cost IS NULL
        RETURN NULL;

    RETURN @Cost * ISNULL(@Quantity,1);
END;
GO

/*
==============================================================
 Function: fn_patient_risk_score
--------------------------------------------------------------
Calculates a simple risk score for a patient based on age and
historical claim frequency. Age is derived from the
patients.date_of_birth column, and claim count is the number
of claims the patient has submitted. The formula
normalizes age and claim count into a 0‑100 scale. This
function can be refined with domain expertise or replaced
with machine learning models. Returns NULL if the patient
does not exist.
==============================================================
*/
GO
CREATE OR ALTER FUNCTION dbo.fn_patient_risk_score (
    @PatientID INT
)
RETURNS DECIMAL(5,2)
AS
BEGIN
    DECLARE @Age INT;
    DECLARE @ClaimCount INT;
    DECLARE @Score DECIMAL(5,2);

    -- Calculate patient age
    SELECT @Age = DATEDIFF(year, date_of_birth, GETDATE())
    FROM oltp.patients
    WHERE patient_id = @PatientID;
    
    -- Count number of claims
    SELECT @ClaimCount = COUNT(*)
    FROM oltp.claims
    WHERE patient_id = @PatientID;
    
    IF @Age IS NULL
        RETURN NULL;

    -- Normalize age and claim count on a 0‑100 scale. Simple heuristic:
    -- risk = (age / 120 * 50) + (claimCount / 50 * 50).
    -- Age is assumed not to exceed 120; claim count is scaled by 50 for
    -- demonstration purposes.
    SET @Score = ((CAST(@Age AS DECIMAL(10,2)) / 120.0) * 50.0) +
                 ((CAST(@ClaimCount AS DECIMAL(10,2)) / 50.0) * 50.0);
    
    IF @Score > 100.0 SET @Score = 100.0;
    RETURN ROUND(@Score, 2);
END;
GO

/*
==============================================================
 End of functions.sql
==============================================================
*/