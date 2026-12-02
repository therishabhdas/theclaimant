begin;

create temporary table correspondence_test_context (
  sender_user_id uuid not null,
  sender_character_id integer not null,
  recipient_user_id uuid not null,
  recipient_character_id integer not null,
  npc_character_id integer not null,
  player_message_id uuid not null,
  foreign_draft_id uuid not null,
  player_thread_id uuid not null,
  npc_message_id uuid not null,
  npc_thread_id uuid not null,
  dispatched_turn integer not null
);
grant select on correspondence_test_context to authenticated;

do $$
declare
  sender_user uuid;
  sender_character integer;
  recipient_user uuid;
  recipient_character integer;
  npc_character integer;
  second_npc_character integer;
  player_draft jsonb;
  foreign_draft jsonb;
  npc_draft jsonb;
  npc_thread_id uuid;
  npc_to_player_thread_id uuid;
  dispatch_result jsonb;
  active_turn integer;
  incoming_status text;
  incoming_content text;
begin
  if to_regclass('public.correspondence_messages') is null
    or to_regclass('public.correspondence_threads') is null then
    raise exception
      'Run supabase/correspondence-system.sql before this regression test.';
  end if;

  select assignment.user_id, assignment.character_id
  into sender_user, sender_character
  from public.user_character_assignments as assignment
  join public.playable_characters as character
    on character.id = assignment.character_id
  where character.is_playable is true
    and coalesce(character.current_life_status, '') not ilike '%dead%'
    and coalesce(character.current_life_status, '') not ilike '%deceased%'
  order by assignment.character_id
  limit 1;
  select assignment.user_id, assignment.character_id
  into recipient_user, recipient_character
  from public.user_character_assignments as assignment
  join public.playable_characters as character
    on character.id = assignment.character_id
  where assignment.user_id <> sender_user
    and character.is_playable is true
    and coalesce(character.current_life_status, '') not ilike '%dead%'
    and coalesce(character.current_life_status, '') not ilike '%deceased%'
  order by assignment.character_id
  limit 1;
  select character.id
  into npc_character
  from public.playable_characters as character
  where character.is_playable is true
    and coalesce(character.current_life_status, '') not ilike '%dead%'
    and coalesce(character.current_life_status, '') not ilike '%deceased%'
    and not exists (
      select 1
      from public.user_character_assignments as assignment
      where assignment.character_id = character.id
    )
  order by character.id
  limit 1;
  select character.id
  into second_npc_character
  from public.playable_characters as character
  where character.is_playable is true
    and character.id <> npc_character
    and coalesce(character.current_life_status, '') not ilike '%dead%'
    and coalesce(character.current_life_status, '') not ilike '%deceased%'
    and not exists (
      select 1
      from public.user_character_assignments as assignment
      where assignment.character_id = character.id
    )
  order by character.id
  limit 1;

  if sender_user is null or recipient_user is null or npc_character is null then
    raise exception
      'This regression requires two active assigned players and one unassigned, living playable character.';
  end if;

  perform set_config('request.jwt.claim.sub', sender_user::text, true);
  perform set_config(
    'request.jwt.claims',
    jsonb_build_object('sub', sender_user::text, 'role', 'authenticated')::text,
    true
  );
  player_draft := public.create_correspondence_draft(
    recipient_character,
    'Private correspondence regression message.',
    null
  );
  active_turn := (player_draft ->> 'draftedTurn')::integer;
  foreign_draft := public.create_correspondence_draft(
    recipient_character,
    'A second letter used to verify sender authorization.',
    null
  );
  dispatch_result := public.dispatch_correspondence_message(
    (player_draft ->> 'messageId')::uuid
  );

  npc_draft := public.create_correspondence_draft(
    npc_character,
    'Player-to-NPC correspondence regression message.',
    null
  );
  insert into public.correspondence_threads (
    participant_a_character_id,
    participant_b_character_id
  )
  values (npc_character, recipient_character)
  returning id into npc_to_player_thread_id;
  insert into public.correspondence_messages (
    thread_id,
    sender_character_id,
    recipient_character_id,
    content,
    drafted_turn
  )
  values (
    npc_to_player_thread_id,
    npc_character,
    recipient_character,
    'A future NPC-to-player message fixture.',
    active_turn
  );
  if second_npc_character is not null then
    insert into public.correspondence_threads (
      participant_a_character_id,
      participant_b_character_id
    )
    values (npc_character, second_npc_character)
    returning id into npc_thread_id;
    insert into public.correspondence_messages (
      thread_id,
      sender_character_id,
      recipient_character_id,
      content,
      drafted_turn
    )
    values (
      npc_thread_id,
      npc_character,
      second_npc_character,
      'A future NPC-to-NPC message fixture.',
      active_turn
    );
  end if;
  perform public.dispatch_correspondence_message(
    (npc_draft ->> 'messageId')::uuid
  );
  active_turn := (dispatch_result ->> 'dispatchedTurn')::integer;
  perform public.advance_correspondence_for_turn(active_turn);

  perform set_config('request.jwt.claim.sub', recipient_user::text, true);
  perform set_config(
    'request.jwt.claims',
    jsonb_build_object('sub', recipient_user::text, 'role', 'authenticated')::text,
    true
  );
  select message.delivery_status, message.content
  into incoming_status, incoming_content
  from public.list_correspondence_messages(
    'inbox',
    (player_draft ->> 'threadId')::uuid
  ) as message
  where message.message_id = (player_draft ->> 'messageId')::uuid;
  if incoming_status is distinct from 'in_transit'
    or incoming_content is distinct from null then
    raise exception 'An undelivered recipient saw letter contents or an incorrect status.';
  end if;

  insert into correspondence_test_context values (
    sender_user,
    sender_character,
    recipient_user,
    recipient_character,
    npc_character,
    (player_draft ->> 'messageId')::uuid,
    (foreign_draft ->> 'messageId')::uuid,
    (player_draft ->> 'threadId')::uuid,
    (npc_draft ->> 'messageId')::uuid,
    (npc_draft ->> 'threadId')::uuid,
    active_turn
  );
end
$$;

set local role authenticated;
select set_config(
  'request.jwt.claim.sub',
  (select recipient_user_id::text from correspondence_test_context),
  true
);
select set_config(
  'request.jwt.claims',
  jsonb_build_object(
    'sub', (select recipient_user_id::text from correspondence_test_context),
    'role', 'authenticated'
  )::text,
  true
);

do $$
declare
  fixture correspondence_test_context%rowtype;
  visible_count integer;
begin
  select * into fixture from correspondence_test_context;

  select count(*) into visible_count
  from public.correspondence_messages as message
  where message.id = fixture.player_message_id;
  if visible_count <> 0 then
    raise exception 'RLS exposed an in-transit letter to its recipient.';
  end if;

  select count(*) into visible_count
  from public.correspondence_threads as thread
  where thread.id = fixture.player_thread_id;
  if visible_count <> 0 then
    raise exception 'RLS exposed an un-delivered conversation record to its recipient.';
  end if;

  select count(*) into visible_count
  from public.correspondence_messages as message
  where message.id = fixture.npc_message_id;
  if visible_count <> 0 then
    raise exception 'RLS exposed an unrelated NPC letter to another player.';
  end if;

  if exists (
    select 1
    from public.list_correspondence_messages('all', fixture.npc_thread_id)
  ) then
    raise exception 'An unrelated assigned character accessed the NPC conversation.';
  end if;
end
$$;

reset role;

do $$
declare
  fixture correspondence_test_context%rowtype;
  result jsonb;
  reply jsonb;
  failed_message jsonb;
  recipient_status text;
  recipient_content text;
begin
  select * into fixture from correspondence_test_context;

  perform public.advance_correspondence_for_turn(fixture.dispatched_turn + 1);
  select message.delivery_status, message.content
  into recipient_status, recipient_content
  from public.list_correspondence_messages('inbox', fixture.player_thread_id) as message
  where message.message_id = fixture.player_message_id;
  if recipient_status is distinct from 'delivered'
    or recipient_content is distinct from 'Private correspondence regression message.' then
    raise exception 'A valid player-to-player letter was not delivered with its content.';
  end if;
  if not exists (
    select 1
    from public.correspondence_messages as message
    where message.id = fixture.npc_message_id
      and message.delivery_status = 'delivered'
  ) then
    raise exception 'A player-to-NPC letter was not delivered after its transit turn.';
  end if;

  perform set_config('request.jwt.claim.sub', fixture.recipient_user_id::text, true);
  perform set_config(
    'request.jwt.claims',
    jsonb_build_object('sub', fixture.recipient_user_id::text, 'role', 'authenticated')::text,
    true
  );
  result := public.mark_correspondence_message_read(fixture.player_message_id);
  if result ->> 'readAt' is null then
    raise exception 'The recipient read timestamp was not persisted.';
  end if;
  reply := public.create_correspondence_draft(
    fixture.sender_character_id,
    'Reply in the original conversation.',
    fixture.player_thread_id
  );
  if reply ->> 'threadId' <> fixture.player_thread_id::text then
    raise exception 'A reply did not remain in the original conversation.';
  end if;

  begin
    perform public.dispatch_correspondence_message(fixture.foreign_draft_id);
    raise exception 'A recipient dispatched a draft sent by another character.';
  exception
    when others then
      if sqlerrm not like '%CORRESPONDENCE_NOT_FOUND%' then
        raise;
      end if;
  end;

  update public.playable_characters
  set current_life_status = 'deceased'
  where id = fixture.npc_character_id;
  failed_message := public.create_correspondence_draft(
    fixture.npc_character_id,
    'A letter to a recipient recorded as deceased.',
    null
  );
  result := public.dispatch_correspondence_message(
    (failed_message ->> 'messageId')::uuid
  );
  perform public.advance_correspondence_for_turn(
    (result ->> 'dispatchedTurn')::integer
  );
  perform public.advance_correspondence_for_turn(
    (result ->> 'dispatchedTurn')::integer + 1
  );
  if not exists (
    select 1
    from public.correspondence_messages as message
    where message.id = (failed_message ->> 'messageId')::uuid
      and message.delivery_status = 'failed'
      and message.failure_reason is not null
  ) then
    raise exception 'A letter to a recorded unavailable recipient did not fail with a reason.';
  end if;

  if not exists (
    select 1
    from public.correspondence_messages as message
    where message.id = fixture.player_message_id
      and message.delivery_status = 'delivered'
      and message.read_at is not null
  ) then
    raise exception 'The original message or its read history was overwritten.';
  end if;

  begin
    perform public.create_correspondence_draft(
      -1,
      'Invalid recipient.',
      null
    );
    raise exception 'An invalid recipient was accepted.';
  exception
    when others then
      if sqlerrm not like '%CORRESPONDENCE_INVALID%' then
        raise;
      end if;
  end;
end
$$;

set local role authenticated;
select set_config(
  'request.jwt.claim.sub',
  (select recipient_user_id::text from correspondence_test_context),
  true
);
select set_config(
  'request.jwt.claims',
  jsonb_build_object(
    'sub', (select recipient_user_id::text from correspondence_test_context),
    'role', 'authenticated'
  )::text,
  true
);

do $$
declare
  fixture correspondence_test_context%rowtype;
  letter_content text;
  read_timestamp timestamptz;
begin
  select * into fixture from correspondence_test_context;
  select message.content, message.read_at
  into letter_content, read_timestamp
  from public.correspondence_messages as message
  where message.id = fixture.player_message_id;
  if letter_content is distinct from 'Private correspondence regression message.'
    or read_timestamp is null then
    raise exception 'RLS did not expose the delivered letter and its persisted read state to its recipient.';
  end if;
  if not exists (
    select 1
    from public.correspondence_threads as thread
    where thread.id = fixture.player_thread_id
  ) then
    raise exception 'RLS did not expose the delivered conversation to its recipient.';
  end if;
  if exists (
    select 1
    from public.correspondence_messages as message
    where message.id = fixture.npc_message_id
  ) then
    raise exception 'RLS exposed a private NPC letter to an unrelated account.';
  end if;
end
$$;

reset role;

rollback;
