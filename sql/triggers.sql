-- ================================================================
--  File:        triggers.sql
--  Description: Contains definitions of database triggers used in
--               the Healthcare Claims Data Pipeline.  Triggers
--               enforce business rules (e.g., validating claim
--               amounts) and write audit entries whenever data
--               changes occur in transactional tables【378066324171672†L172-L204】.
--
--  Notes:
--    • Triggers are created on the OLTP tables. Each trigger
--      writes to an associated audit table when INSERT, UPDATE
--      or DELETE events occur, capturing old and new values.
--    • Validation triggers prevent invalid data from being
--      persisted by raising an error before the transaction
--      completes.
-- ================================================================

/*
==============================================================
 Trigger: Validate claim amount
--------------------------------------------------------------
This AFTER trigger ensures that claim amounts are positive and
within a realistic range. If an invalid value is detected the
trigger raises an error, causing the calling transaction to
rollback. Using AFTER rather than INSTEAD OF ensures that
default values (such as timestamps) are populated before
validation.
==============================================================
*/
GO
CREATE OR ALTER TRIGGER oltp.trg_validate_claim_amount
ON oltp.claims
AFTER INSERT, UPDATE
AS
BEGIN
    SET NOCOUNT ON;

    -- Check for negative or zero claim amounts
    IF EXISTS (
        SELECT 1
        FROM inserted i
        WHERE i.claim_amount <= 0
    )
    BEGIN
        RAISERROR ('Claim amount must be greater than zero.', 16, 1);
        ROLLBACK TRANSACTION;
        RETURN;
    END;

    -- Check for unusually high claim amounts (business rule)
    IF EXISTS (
        SELECT 1
        FROM inserted i
        WHERE i.claim_amount > 100000.00
    )
    BEGIN
        RAISERROR ('Claim amount exceeds maximum allowed threshold.', 16, 1);
        ROLLBACK TRANSACTION;
        RETURN;
    END;
END;
GO

/*
==============================================================
 Trigger: Claims audit log
--------------------------------------------------------------
This trigger captures changes to the claims table and inserts
records into the claims_audit table. It logs the operation
type (INSERT, UPDATE or DELETE), timestamps, user, and the
before/after values of key columns【378066324171672†L193-L251】. This provides a
complete history of claim changes for compliance and
troubleshooting.
==============================================================
*/
GO
CREATE OR ALTER TRIGGER oltp.trg_claims_audit
ON oltp.claims
AFTER INSERT, UPDATE, DELETE
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @operation NVARCHAR(10);

    -- Determine the type of DML operation
    IF EXISTS (SELECT * FROM inserted) AND EXISTS (SELECT * FROM deleted)
        SET @operation = 'UPDATE';
    ELSE IF EXISTS (SELECT * FROM inserted)
        SET @operation = 'INSERT';
    ELSE
        SET @operation = 'DELETE';

    -- Insert audit records for UPDATE and DELETE operations using the deleted table
    IF @operation IN ('UPDATE','DELETE')
    BEGIN
        INSERT INTO oltp.claims_audit(
            claim_id, operation, changed_at, changed_by,
            old_claim_amount, new_claim_amount,
            old_claim_status, new_claim_status,
            old_diagnosis_code, new_diagnosis_code
        )
        SELECT
            d.claim_id,
            @operation,
            GETDATE(),
            SYSTEM_USER,
            d.claim_amount,
            i.claim_amount,
            d.claim_status,
            i.claim_status,
            d.diagnosis_code,
            i.diagnosis_code
        FROM deleted d
        LEFT JOIN inserted i
            ON d.claim_id = i.claim_id;
    END;

    -- Insert audit records for INSERT operations using the inserted table
    IF @operation = 'INSERT'
    BEGIN
        INSERT INTO oltp.claims_audit(
            claim_id, operation, changed_at, changed_by,
            old_claim_amount, new_claim_amount,
            old_claim_status, new_claim_status,
            old_diagnosis_code, new_diagnosis_code
        )
        SELECT
            i.claim_id,
            'INSERT',
            GETDATE(),
            SYSTEM_USER,
            NULL,
            i.claim_amount,
            NULL,
            i.claim_status,
            NULL,
            i.diagnosis_code
        FROM inserted i;
    END;
END;
GO

/*
==============================================================
 Trigger: Payments audit log
--------------------------------------------------------------
Similar to the claims audit trigger, this trigger records
changes to the payments table into payments_audit. It tracks
old and new payment amounts and statuses.
==============================================================
*/
GO
CREATE OR ALTER TRIGGER oltp.trg_payments_audit
ON oltp.payments
AFTER INSERT, UPDATE, DELETE
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @operation NVARCHAR(10);

    IF EXISTS (SELECT * FROM inserted) AND EXISTS (SELECT * FROM deleted)
        SET @operation = 'UPDATE';
    ELSE IF EXISTS (SELECT * FROM inserted)
        SET @operation = 'INSERT';
    ELSE
        SET @operation = 'DELETE';

    IF @operation IN ('UPDATE','DELETE')
    BEGIN
        INSERT INTO oltp.payments_audit(
            payment_id, operation, changed_at, changed_by,
            old_payment_amount, new_payment_amount,
            old_payment_status, new_payment_status
        )
        SELECT
            d.payment_id,
            @operation,
            GETDATE(),
            SYSTEM_USER,
            d.payment_amount,
            i.payment_amount,
            d.payment_status,
            i.payment_status
        FROM deleted d
        LEFT JOIN inserted i
            ON d.payment_id = i.payment_id;
    END;

    IF @operation = 'INSERT'
    BEGIN
        INSERT INTO oltp.payments_audit(
            payment_id, operation, changed_at, changed_by,
            old_payment_amount, new_payment_amount,
            old_payment_status, new_payment_status
        )
        SELECT
            i.payment_id,
            'INSERT',
            GETDATE(),
            SYSTEM_USER,
            NULL,
            i.payment_amount,
            NULL,
            i.payment_status
        FROM inserted i;
    END;
END;
GO

/*
==============================================================
 End of triggers.sql
==============================================================
*/