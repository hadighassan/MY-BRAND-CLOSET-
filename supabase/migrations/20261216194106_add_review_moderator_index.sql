create index if not exists reviews_reviewed_by_idx
  on public.reviews(reviewed_by)
  where reviewed_by is not null;
