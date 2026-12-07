-- A live trip can start and finish on the same calendar day.
alter table public.journeys
  drop constraint journeys_duration_days_check,
  add constraint journeys_duration_days_check check (
    duration_days is null
    or duration_days between 7 and 365
    or (template_id = 'travel' and duration_days between 1 and 6)
    or (origin = 'imported' and duration_days between 1 and 366)
  );
