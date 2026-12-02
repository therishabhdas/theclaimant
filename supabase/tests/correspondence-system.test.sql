begin;

create temporary table correspondence_test_context (
  sender_user_id uuid not null,
  sender_character_id integer not null,
  recipient_user_id uuid,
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
  player_draft jsonb;
  foreign_draft jsonb;
  foreign_draft_id uuid;
  npc_draft jsonb;
  npc_thread_id uuid;
  npc_to_player_thread_id uuid;
  dispatch_result jsonb;
  active_turn integer;
  incoming_status text;
  incoming_content text;
  changed_rows integer;
begin
  if to_regclass('public.correspondence_messages') is null
    or to_regclass('public.correspondence_threads') is null then
    raise exception
      'Run supabase/correspondence-system.sql before this regression test.';
  end if;
  if not exists (
    select 1
    from pg_catalog.pg_trigger as trigger_row
    where trigger_row.tgrelid = 'public.world_state'::regclass
      and trigger_row.tgname = 'world_state_correspondence_turn_advance'
      and not trigger_row.tgisinternal
      and trigger_row.tgenabled <> 'D'
  ) then
    raise exception 'The enabled production world-turn correspondence trigger is required.';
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
  if sender_user is null or npc_character is null then
    raise exception
      'This regression requires one active assigned player and one unassigned, living playable character.';
  end if;
  if recipient_user is null then
    recipient_character := npc_character;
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
  if recipient_user is not null then
    foreign_draft := public.create_correspondence_draft(
      recipient_character,
      'A second letter used to verify sender authorization.',
      (player_draft ->> 'threadId')::uuid
    );
    foreign_draft_id := (foreign_draft ->> 'messageId')::uuid;
  else
    insert into public.correspondence_messages (
      thread_id,
      sender_character_id,
      recipient_character_id,
      content,
      drafted_turn
    )
    values (
      (player_draft ->> 'threadId')::uuid,
      recipient_character,
      sender_character,
      'A draft owned by the other conversation participant.',
      active_turn
    )
    returning id into foreign_draft_id;
  end if;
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
  values (npc_character, sender_character)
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
    sender_character,
    'A future NPC-to-player message fixture.',
    active_turn
  );
  npc_thread_id := npc_to_player_thread_id;
  perform public.dispatch_correspondence_message(
    (npc_draft ->> 'messageId')::uuid
  );
  active_turn := (dispatch_result ->> 'dispatchedTurn')::integer;
  update public.world_state
  set turn_number = active_turn
  where id = 1
    and turn_number = active_turn - 1;
  get diagnostics changed_rows = row_count;
  if changed_rows <> 1 then
    raise exception 'The first actual world-turn increment did not update exactly one world.';
  end if;

  if not exists (
    select 1
    from public.correspondence_messages as message
    where message.id = (player_draft ->> 'messageId')::uuid
      and message.delivery_status = 'in_transit'
      and message.in_transit_turn = active_turn
      and message.in_transit_at is not null
      and message.delivered_turn is null
  ) then
    raise exception 'The production turn trigger did not move the dispatched letter into transit.';
  end if;

  if recipient_user is not null then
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
  end if;

  insert into correspondence_test_context values (
    sender_user,
    sender_character,
    recipient_user,
    recipient_character,
    npc_character,
    (player_draft ->> 'messageId')::uuid,
    foreign_draft_id,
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
  (select sender_user_id::text from correspondence_test_context),
  true
);
select set_config(
  'request.jwt.claims',
  jsonb_build_object(
    'sub', (select sender_user_id::text from correspondence_test_context),
    'role', 'authenticated'
  )::text,
  true
);

do $$
declare
  fixture correspondence_test_context%rowtype;
  visible_count integer;
  mutation_statement text;
  denied_mutations integer := 0;
begin
  select * into fixture from correspondence_test_context;

  select count(*) into visible_count
  from public.correspondence_messages as message
  where message.id = fixture.player_message_id
    and message.content = 'Private correspondence regression message.';
  if visible_count <> 1 then
    raise exception 'The assigned sender could not read their own dispatched message.';
  end if;

  foreach mutation_statement in array array[
    'update public.correspondence_messages set content = content || '' forged'' where id = $1',
    'update public.correspondence_messages set sender_character_id = recipient_character_id where id = $1',
    'update public.correspondence_messages set recipient_character_id = sender_character_id where id = $1',
    'delete from public.correspondence_messages where id = $1',
    'update public.correspondence_threads set participant_a_character_id = participant_b_character_id where id = $1',
    'delete from public.correspondence_threads where id = $1'
  ] loop
    begin
      execute mutation_statement using fixture.player_message_id;
      raise exception 'CORRESPONDENCE_TEST_EXPECTED_PRIVILEGE_DENIAL';
    exception
      when insufficient_privilege then
        denied_mutations := denied_mutations + 1;
      when others then
        if sqlerrm = 'CORRESPONDENCE_TEST_EXPECTED_PRIVILEGE_DENIAL' then
          raise exception 'Authenticated correspondence writes must be denied.';
        end if;
        raise;
    end;
  end loop;
  if denied_mutations <> 6 then
    raise exception 'Not all authenticated message and thread mutations were denied.';
  end if;
end
$$;

select set_config(
  'request.jwt.claim.sub',
  (select coalesce(recipient_user_id, sender_user_id)::text from correspondence_test_context),
  true
);
select set_config(
  'request.jwt.claims',
  jsonb_build_object(
    'sub', (select coalesce(recipient_user_id, sender_user_id)::text from correspondence_test_context),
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

  if fixture.recipient_user_id is not null then
    select count(*) into visible_count
    from public.correspondence_messages as message
    where message.id = fixture.player_message_id;
    if visible_count <> 0 then
      raise exception 'RLS exposed an in-transit letter to its recipient.';
    end if;

    select count(*) into visible_count
    from public.correspondence_threads as thread
    where thread.id = fixture.player_thread_id;
    if visible_count <> 1 then
      raise exception 'RLS did not expose the pending conversation metadata to its recipient.';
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
  mutation_statement text;
  expected_fragment text;
  changed_rows integer;
  active_turn integer;
begin
  select * into fixture from correspondence_test_context;

  update public.world_state
  set turn_number = fixture.dispatched_turn + 1
  where id = 1
    and turn_number = fixture.dispatched_turn;
  get diagnostics changed_rows = row_count;
  if changed_rows <> 1 then
    raise exception 'The second actual world-turn increment did not update exactly one world.';
  end if;

  select message.delivery_status, message.content
  into recipient_status, recipient_content
  from public.list_correspondence_messages(
    case when fixture.recipient_user_id is not null then 'inbox' else 'sent' end,
    fixture.player_thread_id
  ) as message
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
      and message.delivered_turn = fixture.dispatched_turn + 1
      and message.delivered_at is not null
  ) then
    raise exception 'A player-to-NPC letter was not delivered after its transit turn.';
  end if;

  if fixture.recipient_user_id is not null then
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
  else
    perform set_config('request.jwt.claim.sub', fixture.sender_user_id::text, true);
    perform set_config(
      'request.jwt.claims',
      jsonb_build_object('sub', fixture.sender_user_id::text, 'role', 'authenticated')::text,
      true
    );
    reply := public.create_correspondence_draft(
      fixture.npc_character_id,
      'Follow-up in the original conversation.',
      fixture.player_thread_id
    );
  end if;
  if reply ->> 'threadId' <> fixture.player_thread_id::text then
    raise exception 'A reply did not remain in the original conversation.';
  end if;
  if not exists (
    select 1
    from public.correspondence_messages as message
    where message.id = (reply ->> 'messageId')::uuid
      and message.sender_character_id = case
        when fixture.recipient_user_id is not null then fixture.recipient_character_id
        else fixture.sender_character_id
      end
      and message.recipient_character_id = case
        when fixture.recipient_user_id is not null then fixture.sender_character_id
        else fixture.npc_character_id
      end
      and message.thread_id = fixture.player_thread_id
      and message.delivery_status = 'drafted'
  ) then
    raise exception 'A reply did not use the authenticated character as its sender.';
  end if;

  begin
    perform public.dispatch_correspondence_message(fixture.foreign_draft_id);
    raise exception 'A character dispatched a draft sent by another character.';
  exception
    when others then
      if sqlerrm not like '%CORRESPONDENCE_NOT_FOUND%' then
        raise;
      end if;
  end;

  for mutation_statement, expected_fragment in
    select test_case.statement, test_case.expected_fragment
    from (values
      ('update public.correspondence_messages set content = content || '' forged'' where id = $1', 'CORRESPONDENCE_IMMUTABLE'),
      ('update public.correspondence_messages set sender_character_id = recipient_character_id where id = $1', 'CORRESPONDENCE_IMMUTABLE'),
      ('update public.correspondence_messages set recipient_character_id = sender_character_id where id = $1', 'CORRESPONDENCE_IMMUTABLE'),
      ('delete from public.correspondence_messages where id = $1', 'CORRESPONDENCE_IMMUTABLE'),
      ('update public.correspondence_threads set participant_a_character_id = participant_b_character_id where id = $1', 'CORRESPONDENCE_IMMUTABLE'),
      ('delete from public.correspondence_threads where id = $1', 'CORRESPONDENCE_IMMUTABLE'),
      ('update public.correspondence_messages set delivery_status = ''in_transit'' where id = $1', 'CORRESPONDENCE_INVALID_TRANSITION'),
      ('update public.correspondence_messages set delivery_status = ''delivered'' where id = $1', 'CORRESPONDENCE_INVALID_TRANSITION')
    ) as test_case(statement, expected_fragment)
  loop
    begin
      if mutation_statement like '%correspondence_threads%' then
        execute mutation_statement using fixture.player_thread_id;
      elsif mutation_statement like '%delivery_status = ''delivered''%' then
        execute mutation_statement using fixture.foreign_draft_id;
      else
        execute mutation_statement using fixture.player_message_id;
      end if;
      raise exception 'CORRESPONDENCE_TEST_EXPECTED_IMMUTABILITY_REJECTION';
    exception
      when others then
        if sqlerrm = 'CORRESPONDENCE_TEST_EXPECTED_IMMUTABILITY_REJECTION' then
          raise exception 'A protected correspondence mutation unexpectedly succeeded.';
        end if;
        if position(expected_fragment in sqlerrm) = 0 then
          raise;
        end if;
    end;
  end loop;

  begin
    insert into public.correspondence_messages (
      thread_id,
      sender_character_id,
      recipient_character_id,
      content,
      drafted_turn
    )
    values (
      fixture.player_thread_id,
      (
        select character.id
        from public.playable_characters as character
        where character.id <> fixture.sender_character_id
          and character.id <> fixture.recipient_character_id
        order by character.id
        limit 1
      ),
      fixture.recipient_character_id,
      'An invalid participant pair.',
      fixture.dispatched_turn + 2
    );
    raise exception 'CORRESPONDENCE_TEST_EXPECTED_THREAD_REJECTION';
  exception
    when others then
      if sqlerrm = 'CORRESPONDENCE_TEST_EXPECTED_THREAD_REJECTION' then
        raise exception 'A message with participants outside its thread was accepted.';
      end if;
      if sqlerrm not like '%CORRESPONDENCE_INVALID%' then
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
  active_turn := (result ->> 'dispatchedTurn')::integer;
  update public.world_state
  set turn_number = active_turn
  where id = 1
    and turn_number = active_turn - 1;
  get diagnostics changed_rows = row_count;
  if changed_rows <> 1 or not exists (
    select 1
    from public.correspondence_messages as message
    where message.id = (failed_message ->> 'messageId')::uuid
      and message.delivery_status = 'in_transit'
      and message.in_transit_turn = active_turn
  ) then
    raise exception 'The production trigger did not place the unavailable-recipient letter in transit.';
  end if;

  update public.world_state
  set turn_number = active_turn + 1
  where id = 1
    and turn_number = active_turn;
  get diagnostics changed_rows = row_count;
  if changed_rows <> 1 then
    raise exception 'The unavailable-recipient delivery turn did not advance the world.';
  end if;
  if not exists (
    select 1
    from public.correspondence_messages as message
    where message.id = (failed_message ->> 'messageId')::uuid
      and message.delivery_status = 'failed'
      and message.failed_turn = active_turn + 1
      and message.failed_at is not null
      and message.failure_reason is not null
  ) then
    raise exception 'The production turn trigger did not fail delivery to a recorded deceased recipient.';
  end if;

  if fixture.recipient_user_id is not null and not exists (
    select 1
    from public.correspondence_messages as message
    where message.id = fixture.player_message_id
      and message.delivery_status = 'delivered'
      and message.read_at is not null
  ) then
    raise exception 'The original message or its read history was overwritten.';
  elsif fixture.recipient_user_id is null and not exists (
    select 1
    from public.correspondence_messages as message
    where message.id = fixture.player_message_id
      and message.delivery_status = 'delivered'
      and message.content = 'Private correspondence regression message.'
  ) then
    raise exception 'The original delivered message was not preserved.';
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
  (select coalesce(recipient_user_id, sender_user_id)::text from correspondence_test_context),
  true
);
select set_config(
  'request.jwt.claims',
  jsonb_build_object(
    'sub', (select coalesce(recipient_user_id, sender_user_id)::text from correspondence_test_context),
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
  if letter_content is distinct from 'Private correspondence regression message.' then
    raise exception 'RLS did not expose the delivered letter to a conversation participant.';
  end if;
  if fixture.recipient_user_id is not null and read_timestamp is null then
    raise exception 'RLS did not expose the delivered read state to its recipient.';
  end if;
  if fixture.recipient_user_id is null and read_timestamp is not null then
    raise exception 'The sender marked their own letter as read.';
  end if;
  if not exists (
    select 1
    from public.correspondence_threads as thread
    where thread.id = fixture.player_thread_id
  ) then
    raise exception 'RLS did not expose the delivered conversation to its recipient.';
  end if;
  if fixture.recipient_user_id is not null and exists (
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
