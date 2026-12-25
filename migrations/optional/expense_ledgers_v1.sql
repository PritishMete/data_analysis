-- Existing clients can still write their old category-only records.
ALTER TABLE personal_finance.entries ADD COLUMN ledger text
    CHECK (length(ledger) BETWEEN 1 AND 24);
UPDATE personal_finance.entries SET ledger = CASE
    WHEN category IN ('Slice / Opening', 'Slice / Transfer', 'Slice / Income', 'Slice / Spending')
    THEN 'Slice' ELSE 'Personal' END;
ALTER TABLE personal_finance.telegram_access ADD COLUMN active_ledger text
    CHECK (length(active_ledger) BETWEEN 1 AND 24);
