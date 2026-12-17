-- Biological sex assigned at birth gets four choices: female, male,
-- intersex and unspecified (Prefer not to say). Null stays "not set yet".
-- The formulas use values midway between female and male for the two new ones.
alter table public.profile
  drop constraint profile_sex_check;

alter table public.profile
  add constraint profile_sex_check
    check (sex in ('female', 'male', 'intersex', 'unspecified'));
