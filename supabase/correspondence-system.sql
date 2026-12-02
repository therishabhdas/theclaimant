begin;

create table if not exists public.correspondence_threads (
  id uuid primary key default gen_random_uuid(),
  participant_a_character_id integer not null
    references public.playable_characters(id) on delete restrict,
  participant_b_character_id integer not null
    references public.playable_characters(id) on delete restrict,
  created_at timestamptz not null default now(),
  constraint correspondence_threads_distinct_participants
    check (participant_a_character_id <> participant_b_character_id)
);

create index if not exists correspondence_threads_participant_a_idx
  on public.correspondence_threads (participant_a_character_id, created_at desc);
create index if not exists correspondence_threads_participant_b_idx
  on public.correspondence_threads (participant_b_character_id, created_at desc);

create table if not exists public.correspondence_messages (
  id uuid primary key default gen_random_uuid(),
  thread_id uuid not null
    references public.correspondence_threads(id) on delete restrict,
  sender_character_id integer not null
    references public.playable_characters(id) on delete restrict,
  recipient_character_id integer not null
    references public.playable_characters(id) on delete restrict,
  content text not null,
  delivery_status text not null default 'drafted'
    check (delivery_status in ('drafted', 'dispatched', 'in_transit', 'delivered', 'failed')),
  drafted_turn integer not null check (drafted_turn > 0),
  created_at timestamptz not null default now(),
  dispatched_turn integer,
  dispatched_at timestamptz,
  in_transit_turn integer,
  in_transit_at timestamptz,
  delivered_turn integer,
  delivered_at timestamptz,
  failed_turn integer,
  failed_at timestamptz,
  failure_reason text,
  read_at timestamptz,
  constraint correspondence_messages_distinct_participants
    check (sender_character_id <> recipient_character_id),
  constraint correspondence_messages_content_check
    check (length(trim(content)) between 1 and 6000),
  constraint correspondence_messages_turns_check
    check (
      (dispatched_turn is null or dispatched_turn >= drafted_turn)
      and (in_transit_turn is null or in_transit_turn >= drafted_turn)
      and (delivered_turn is null or delivered_turn >= drafted_turn)
      and (failed_turn is null or failed_turn >= drafted_turn)
    ),
  constraint correspondence_messages_status_timestamps_check
    check (
      (
        delivery_status = 'drafted'
        and dispatched_turn is null and dispatched_at is null
        and in_transit_turn is null and in_transit_at is null
        and delivered_turn is null and delivered_at is null
        and failed_turn is null and failed_at is null
        and failure_reason is null
      )
      or (
        delivery_status = 'dispatched'
        and dispatched_turn is not null and dispatched_at is not null
        and in_transit_turn is null and in_transit_at is null
        and delivered_turn is null and delivered_at is null
        and failed_turn is null and failed_at is null
        and failure_reason is null
      )
      or (
        delivery_status = 'in_transit'
        and dispatched_turn is not null and dispatched_at is not null
        and in_transit_turn is not null and in_transit_at is not null
        and delivered_turn is null and delivered_at is null
        and failed_turn is null and failed_at is null
        and failure_reason is null
      )
      or (
        delivery_status = 'delivered'
        and dispatched_turn is not null and dispatched_at is not null
        and in_transit_turn is not null and in_transit_at is not null
        and delivered_turn is not null and delivered_at is not null
        and failed_turn is null and failed_at is null
        and failure_reason is null
      )
      or (
        delivery_status = 'failed'
        and dispatched_turn is not null and dispatched_at is not null
        and in_transit_turn is not null and in_transit_at is not null
        and delivered_turn is null and delivered_at is null
        and failed_turn is not null and failed_at is not null
        and failure_reason is not null
        and length(trim(failure_reason)) > 0
      )
    ),
  constraint correspondence_messages_read_check
    check (read_at is null or delivery_status = 'delivered')
);

create index if not exists correspondence_messages_sender_created_idx
  on public.correspondence_messages (sender_character_id, created_at desc);
create index if not exists correspondence_messages_recipient_created_idx
  on public.correspondence_messages (recipient_character_id, created_at desc);
create index if not exists correspondence_messages_thread_created_idx
  on public.correspondence_messages (thread_id, created_at, id);

alter table public.correspondence_threads enable row level security;
alter table public.correspondence_messages enable row level security;

create or replace function public.validate_correspondence_message_thread()
returns trigger
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
begin
  if not exists (
    select 1
    from public.correspondence_threads as thread
    where thread.id = new.thread_id
      and (
        (
          thread.participant_a_character_id = new.sender_character_id
          and thread.participant_b_character_id = new.recipient_character_id
        )
        or (
          thread.participant_b_character_id = new.sender_character_id
          and thread.participant_a_character_id = new.recipient_character_id
        )
      )
  ) then
    raise exception 'CORRESPONDENCE_INVALID: Message participants must match the conversation.';
  end if;
  return new;
end
$$;

drop trigger if exists correspondence_messages_validate_thread
  on public.correspondence_messages;
create trigger correspondence_messages_validate_thread
  before insert on public.correspondence_messages
  for each row execute function public.validate_correspondence_message_thread();

create or replace function public.prevent_correspondence_history_removal()
returns trigger
language plpgsql
set search_path = pg_catalog, public
as $$
begin
  raise exception 'CORRESPONDENCE_IMMUTABLE: Conversation history cannot be removed or rewritten.';
end
$$;

drop trigger if exists correspondence_threads_immutable
  on public.correspondence_threads;
create trigger correspondence_threads_immutable
  before update or delete on public.correspondence_threads
  for each row execute function public.prevent_correspondence_history_removal();

drop trigger if exists correspondence_messages_immutable_delete
  on public.correspondence_messages;
create trigger correspondence_messages_immutable_delete
  before delete on public.correspondence_messages
  for each row execute function public.prevent_correspondence_history_removal();

create or replace function public.current_correspondence_character_id()
returns integer
language sql
stable
security definer
set search_path = pg_catalog, public
as $$
  select assignment.character_id
  from public.user_character_assignments as assignment
  where assignment.user_id = (select auth.uid())
$$;

revoke all on function public.current_correspondence_character_id() from public, anon, service_role;
grant execute on function public.current_correspondence_character_id() to authenticated;

drop policy if exists correspondence_threads_participant_read
  on public.correspondence_threads;
create policy correspondence_threads_participant_read
  on public.correspondence_threads
  for select to authenticated
  using (
    (
      participant_a_character_id = public.current_correspondence_character_id()
      or participant_b_character_id = public.current_correspondence_character_id()
    )
    and exists (
      select 1
      from public.correspondence_messages as message
      where message.thread_id = correspondence_threads.id
        and (
          message.sender_character_id = public.current_correspondence_character_id()
          or (
            message.recipient_character_id = public.current_correspondence_character_id()
            and message.delivery_status <> 'drafted'
          )
        )
    )
  );

drop policy if exists correspondence_messages_participant_read
  on public.correspondence_messages;
create policy correspondence_messages_participant_read
  on public.correspondence_messages
  for select to authenticated
  using (
    sender_character_id = public.current_correspondence_character_id()
    or (
      recipient_character_id = public.current_correspondence_character_id()
      and delivery_status = 'delivered'
    )
  );

revoke all on table public.correspondence_threads
  from public, anon, authenticated;
revoke all on table public.correspondence_messages
  from public, anon, authenticated;
revoke all on table public.correspondence_threads,
  public.correspondence_messages from service_role;
grant select on table public.correspondence_threads,
  public.correspondence_messages to authenticated;

create or replace function public.guard_correspondence_message_update()
returns trigger
language plpgsql
set search_path = pg_catalog, public
as $$
begin
  if new.id is distinct from old.id
    or new.thread_id is distinct from old.thread_id
    or new.sender_character_id is distinct from old.sender_character_id
    or new.recipient_character_id is distinct from old.recipient_character_id
    or new.content is distinct from old.content
    or new.drafted_turn is distinct from old.drafted_turn
    or new.created_at is distinct from old.created_at then
    raise exception 'CORRESPONDENCE_IMMUTABLE: Message identity and content cannot be changed.';
  end if;

  if new.read_at is distinct from old.read_at then
    if old.delivery_status <> 'delivered'
      or new.delivery_status <> 'delivered'
      or old.read_at is not null
      or new.read_at is null
      or new.dispatched_turn is distinct from old.dispatched_turn
      or new.dispatched_at is distinct from old.dispatched_at
      or new.in_transit_turn is distinct from old.in_transit_turn
      or new.in_transit_at is distinct from old.in_transit_at
      or new.delivered_turn is distinct from old.delivered_turn
      or new.delivered_at is distinct from old.delivered_at
      or new.failed_turn is distinct from old.failed_turn
      or new.failed_at is distinct from old.failed_at
      or new.failure_reason is distinct from old.failure_reason then
      raise exception 'CORRESPONDENCE_INVALID_TRANSITION: Read state can only be recorded once after delivery.';
    end if;
    return new;
  end if;

  if old.delivery_status = 'drafted'
    and new.delivery_status = 'dispatched'
    and new.dispatched_turn is not null
    and new.dispatched_at is not null
    and new.in_transit_turn is null
    and new.in_transit_at is null
    and new.delivered_turn is null
    and new.delivered_at is null
    and new.failed_turn is null
    and new.failed_at is null
    and new.failure_reason is null then
    return new;
  end if;

  if old.delivery_status = 'dispatched'
    and new.delivery_status = 'in_transit'
    and new.dispatched_turn is not distinct from old.dispatched_turn
    and new.dispatched_at is not distinct from old.dispatched_at
    and new.in_transit_turn is not null
    and new.in_transit_at is not null
    and new.delivered_turn is null
    and new.delivered_at is null
    and new.failed_turn is null
    and new.failed_at is null
    and new.failure_reason is null then
    return new;
  end if;

  if old.delivery_status = 'in_transit'
    and new.delivery_status = 'delivered'
    and new.dispatched_turn is not distinct from old.dispatched_turn
    and new.dispatched_at is not distinct from old.dispatched_at
    and new.in_transit_turn is not distinct from old.in_transit_turn
    and new.in_transit_at is not distinct from old.in_transit_at
    and new.delivered_turn is not null
    and new.delivered_at is not null
    and new.failed_turn is null
    and new.failed_at is null
    and new.failure_reason is null then
    return new;
  end if;

  if old.delivery_status = 'in_transit'
    and new.delivery_status = 'failed'
    and new.dispatched_turn is not distinct from old.dispatched_turn
    and new.dispatched_at is not distinct from old.dispatched_at
    and new.in_transit_turn is not distinct from old.in_transit_turn
    and new.in_transit_at is not distinct from old.in_transit_at
    and new.delivered_turn is null
    and new.delivered_at is null
    and new.failed_turn is not null
    and new.failed_at is not null
    and length(trim(new.failure_reason)) > 0 then
    return new;
  end if;

  raise exception 'CORRESPONDENCE_INVALID_TRANSITION: This message state cannot be changed.';
end
$$;

drop trigger if exists correspondence_messages_guard_update
  on public.correspondence_messages;
create trigger correspondence_messages_guard_update
  before update on public.correspondence_messages
  for each row execute function public.guard_correspondence_message_update();

create or replace function public.create_correspondence_draft(
  p_recipient_character_id integer,
  p_content text,
  p_thread_id uuid default null
)
returns jsonb
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
declare
  actor_character_id integer;
  active_turn integer;
  selected_thread_id uuid;
  new_message_id uuid;
begin
  actor_character_id := public.current_correspondence_character_id();
  if actor_character_id is null then
    raise exception 'CORRESPONDENCE_NOT_ASSIGNED: No character is assigned to this account.';
  end if;
  if p_recipient_character_id is null
    or p_recipient_character_id = actor_character_id
    or p_content is null
    or length(trim(p_content)) not between 1 and 6000 then
    raise exception 'CORRESPONDENCE_INVALID: Choose another playable character and provide a letter of 1-6000 characters.';
  end if;
  if not exists (
    select 1
    from public.playable_characters as character
    where character.id = p_recipient_character_id
      and character.is_playable is true
  ) then
    raise exception 'CORRESPONDENCE_INVALID: The recipient is not a playable character.';
  end if;

  select state.turn_number + 1
  into active_turn
  from public.world_state as state
  where state.id = 1
  for share;
  if active_turn is null then
    raise exception 'CORRESPONDENCE_UNAVAILABLE: The shared world turn is unavailable.';
  end if;

  if p_thread_id is null then
    insert into public.correspondence_threads (
      participant_a_character_id,
      participant_b_character_id
    )
    values (actor_character_id, p_recipient_character_id)
    returning id into selected_thread_id;
  else
    select thread.id
    into selected_thread_id
    from public.correspondence_threads as thread
    where thread.id = p_thread_id
      and (
        (
          thread.participant_a_character_id = actor_character_id
          and thread.participant_b_character_id = p_recipient_character_id
        )
        or (
          thread.participant_b_character_id = actor_character_id
          and thread.participant_a_character_id = p_recipient_character_id
        )
      );
    if selected_thread_id is null then
      raise exception 'CORRESPONDENCE_NOT_FOUND: The conversation is unavailable.';
    end if;
  end if;

  insert into public.correspondence_messages (
    thread_id,
    sender_character_id,
    recipient_character_id,
    content,
    drafted_turn
  )
  values (
    selected_thread_id,
    actor_character_id,
    p_recipient_character_id,
    p_content,
    active_turn
  )
  returning id into new_message_id;

  return jsonb_build_object(
    'messageId', new_message_id,
    'threadId', selected_thread_id,
    'deliveryStatus', 'drafted',
    'draftedTurn', active_turn
  );
end
$$;

create or replace function public.dispatch_correspondence_message(
  p_message_id uuid
)
returns jsonb
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
declare
  actor_character_id integer;
  active_turn integer;
  dispatched_message public.correspondence_messages%rowtype;
begin
  actor_character_id := public.current_correspondence_character_id();
  if actor_character_id is null then
    raise exception 'CORRESPONDENCE_NOT_ASSIGNED: No character is assigned to this account.';
  end if;

  select state.turn_number + 1
  into active_turn
  from public.world_state as state
  where state.id = 1
  for share;
  if active_turn is null then
    raise exception 'CORRESPONDENCE_UNAVAILABLE: The shared world turn is unavailable.';
  end if;

  update public.correspondence_messages as message
  set delivery_status = 'dispatched',
      dispatched_turn = active_turn,
      dispatched_at = now()
  where message.id = p_message_id
    and message.sender_character_id = actor_character_id
    and message.delivery_status = 'drafted'
  returning message.* into dispatched_message;
  if not found then
    raise exception 'CORRESPONDENCE_NOT_FOUND: The draft is unavailable.';
  end if;

  return jsonb_build_object(
    'messageId', dispatched_message.id,
    'threadId', dispatched_message.thread_id,
    'deliveryStatus', dispatched_message.delivery_status,
    'dispatchedTurn', dispatched_message.dispatched_turn
  );
end
$$;

create or replace function public.mark_correspondence_message_read(
  p_message_id uuid
)
returns jsonb
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
declare
  actor_character_id integer;
  read_message public.correspondence_messages%rowtype;
begin
  actor_character_id := public.current_correspondence_character_id();
  if actor_character_id is null then
    raise exception 'CORRESPONDENCE_NOT_ASSIGNED: No character is assigned to this account.';
  end if;

  update public.correspondence_messages as message
  set read_at = coalesce(message.read_at, now())
  where message.id = p_message_id
    and message.recipient_character_id = actor_character_id
    and message.delivery_status = 'delivered'
  returning message.* into read_message;
  if not found then
    raise exception 'CORRESPONDENCE_NOT_FOUND: The delivered letter is unavailable.';
  end if;

  return jsonb_build_object(
    'messageId', read_message.id,
    'threadId', read_message.thread_id,
    'readAt', read_message.read_at
  );
end
$$;

create or replace function public.list_correspondence_messages(
  p_folder text default 'inbox',
  p_thread_id uuid default null
)
returns table (
  message_id uuid,
  thread_id uuid,
  sender_character_id integer,
  sender_name text,
  recipient_character_id integer,
  recipient_name text,
  content text,
  delivery_status text,
  drafted_turn integer,
  created_at timestamptz,
  dispatched_turn integer,
  dispatched_at timestamptz,
  in_transit_turn integer,
  in_transit_at timestamptz,
  delivered_turn integer,
  delivered_at timestamptz,
  failed_turn integer,
  failed_at timestamptz,
  failure_reason text,
  read_at timestamptz
)
language plpgsql
stable
security definer
set search_path = pg_catalog, public
as $$
declare
  actor_character_id integer;
begin
  actor_character_id := public.current_correspondence_character_id();
  if actor_character_id is null then
    raise exception 'CORRESPONDENCE_NOT_ASSIGNED: No character is assigned to this account.';
  end if;
  if p_folder is null or p_folder not in ('inbox', 'sent', 'all') then
    raise exception 'CORRESPONDENCE_INVALID: Choose a valid letter folder.';
  end if;

  return query
  select
    message.id,
    message.thread_id,
    message.sender_character_id,
    sender.display_name,
    message.recipient_character_id,
    recipient.display_name,
    case
      when message.sender_character_id = actor_character_id
        or message.delivery_status = 'delivered'
        then message.content
      else null
    end,
    message.delivery_status,
    message.drafted_turn,
    message.created_at,
    message.dispatched_turn,
    message.dispatched_at,
    message.in_transit_turn,
    message.in_transit_at,
    message.delivered_turn,
    message.delivered_at,
    message.failed_turn,
    message.failed_at,
    message.failure_reason,
    message.read_at
  from public.correspondence_messages as message
  join public.playable_characters as sender
    on sender.id = message.sender_character_id
  join public.playable_characters as recipient
    on recipient.id = message.recipient_character_id
  where (
      message.sender_character_id = actor_character_id
      or (
        message.recipient_character_id = actor_character_id
        and message.delivery_status <> 'drafted'
      )
    )
    and (
      p_folder = 'all'
      or (
        p_folder = 'inbox'
        and message.recipient_character_id = actor_character_id
        and message.delivery_status <> 'drafted'
      )
      or (
        p_folder = 'sent'
        and message.sender_character_id = actor_character_id
      )
    )
    and (p_thread_id is null or message.thread_id = p_thread_id)
  order by message.created_at desc, message.id desc;
end
$$;

create or replace function public.advance_correspondence_for_turn(
  p_turn_number integer
)
returns void
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
begin
  if p_turn_number is null or p_turn_number < 1 then
    raise exception 'CORRESPONDENCE_INVALID: Turn number must be positive.';
  end if;

  update public.correspondence_messages as message
  set delivery_status = 'in_transit',
      in_transit_turn = p_turn_number,
      in_transit_at = now()
  where message.delivery_status = 'dispatched'
    and message.dispatched_turn <= p_turn_number;

  update public.correspondence_messages as message
  set delivery_status = case
        when not recipient.is_playable
          or coalesce(recipient.current_life_status, '') ilike '%dead%'
          or coalesce(recipient.current_life_status, '') ilike '%deceased%'
          then 'failed'
        else 'delivered'
      end,
      delivered_turn = case
        when recipient.is_playable
          and coalesce(recipient.current_life_status, '') not ilike '%dead%'
          and coalesce(recipient.current_life_status, '') not ilike '%deceased%'
          then p_turn_number
        else null
      end,
      delivered_at = case
        when recipient.is_playable
          and coalesce(recipient.current_life_status, '') not ilike '%dead%'
          and coalesce(recipient.current_life_status, '') not ilike '%deceased%'
          then now()
        else null
      end,
      failed_turn = case
        when not recipient.is_playable
          or coalesce(recipient.current_life_status, '') ilike '%dead%'
          or coalesce(recipient.current_life_status, '') ilike '%deceased%'
          then p_turn_number
        else null
      end,
      failed_at = case
        when not recipient.is_playable
          or coalesce(recipient.current_life_status, '') ilike '%dead%'
          or coalesce(recipient.current_life_status, '') ilike '%deceased%'
          then now()
        else null
      end,
      failure_reason = case
        when not recipient.is_playable
          or coalesce(recipient.current_life_status, '') ilike '%dead%'
          or coalesce(recipient.current_life_status, '') ilike '%deceased%'
          then 'The recipient is recorded as unavailable.'
        else null
      end
  from public.playable_characters as recipient
  where message.delivery_status = 'in_transit'
    and message.in_transit_turn < p_turn_number
    and recipient.id = message.recipient_character_id;
end
$$;

create or replace function public.on_correspondence_world_turn_advanced()
returns trigger
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
begin
  if new.turn_number > old.turn_number then
    perform public.advance_correspondence_for_turn(new.turn_number);
  end if;
  return new;
end
$$;

drop trigger if exists world_state_correspondence_turn_advance
  on public.world_state;
create trigger world_state_correspondence_turn_advance
  after update of turn_number on public.world_state
  for each row
  when (new.turn_number > old.turn_number)
  execute function public.on_correspondence_world_turn_advanced();

revoke all on function public.guard_correspondence_message_update() from public, anon, authenticated;
revoke all on function public.validate_correspondence_message_thread() from public, anon, authenticated;
revoke all on function public.prevent_correspondence_history_removal() from public, anon, authenticated;
revoke all on function public.on_correspondence_world_turn_advanced() from public, anon, authenticated;
revoke all on function public.create_correspondence_draft(integer, text, uuid) from public, anon, service_role;
revoke all on function public.dispatch_correspondence_message(uuid) from public, anon, service_role;
revoke all on function public.mark_correspondence_message_read(uuid) from public, anon, service_role;
revoke all on function public.list_correspondence_messages(text, uuid) from public, anon, service_role;
revoke all on function public.advance_correspondence_for_turn(integer) from public, anon, authenticated, service_role;
grant execute on function public.create_correspondence_draft(integer, text, uuid) to authenticated;
grant execute on function public.dispatch_correspondence_message(uuid) to authenticated;
grant execute on function public.mark_correspondence_message_read(uuid) to authenticated;
grant execute on function public.list_correspondence_messages(text, uuid) to authenticated;
commit;
