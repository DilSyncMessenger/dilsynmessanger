-- Supabase Dashboard > SQL Editor mein paste karke Run karein

create table public.profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  name text,
  email text
);

create table public.messages (
  id bigint generated always as identity primary key,
  sender_id uuid not null references auth.users(id),
  receiver_id uuid not null references auth.users(id),
  content text not null,
  created_at timestamptz not null default now()
);

alter table public.profiles enable row level security;
alter table public.messages enable row level security;

create policy "profiles read" on public.profiles
  for select to authenticated using (true);

create policy "messages read own" on public.messages
  for select to authenticated
  using (auth.uid() = sender_id or auth.uid() = receiver_id);

create policy "messages send own" on public.messages
  for insert to authenticated
  with check (auth.uid() = sender_id);

create or replace function public.handle_new_user()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  insert into public.profiles (id, name, email)
  values (new.id, coalesce(new.raw_user_meta_data->>'name', split_part(new.email,'@',1)), new.email);
  return new;
end; $$;

create trigger on_auth_user_created
  after insert on auth.users
  for each row execute function public.handle_new_user();

alter publication supabase_realtime add table public.messages;
