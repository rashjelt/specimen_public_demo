-- Archive a template (keho, 2026-11-12, your request): an archived
-- template leaves Train's chips and can be restored from the Archived
-- list. It keeps its exercises, and the workouts done from it keep their
-- link and title. Every existing template is not archived.

alter table public.workout_templates
  add column archived boolean not null default false;
