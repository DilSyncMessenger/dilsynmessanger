-- Batch 1 (ticks, last seen, media, reply, delete) - Supabase par pehle hi lag chuka hai.
-- Sirf record ke liye. Naye project par supabase.sql ke baad ye chalayen.
alter table public.messages
  add column if not exists type text not null default 'text',
  add column if not exists media_url text,
  add column if not exists file_name text,
  add column if not exists reply_to bigint references public.messages(id) on delete set null,
  add column if not exists delivered_at timestamptz,
  add column if not exists read_at timestamptz,
  add column if not exists deleted boolean not null default false;
alter table public.messages add constraint messages_type_check check (type in ('text','image','audio','file'));
alter table public.profiles add column if not exists last_seen timestamptz;
-- (policies, trigger messages_guard, storage bucket chat-media: Supabase project mein pehle se maujood)
