-- Apply once to a database created before the literary form column existed.
ALTER TABLE published_entries
  ADD COLUMN literary_form TEXT NOT NULL DEFAULT 'freeform';
ALTER TABLE published_entries ADD COLUMN entry_date TEXT;
