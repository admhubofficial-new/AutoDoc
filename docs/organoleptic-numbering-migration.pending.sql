-- Draft migration: generate canonical filename using Supabase CLI after reconciling prior ledger drift.
-- Run only after testing on disposable DB. Existing SJ-derived ORG numbers remain reserved.
begin;
set local lock_timeout = '5s';
alter table public.counters drop constraint counters_jenis_check;
alter table public.counters add constraint counters_jenis_check check (jenis in ('SJ','BAST','ORG'));
create table public.organoleptic_numbers (
 distribution_id uuid not null references public.distributions(id) on delete cascade,
 recipient_id uuid not null references public.recipients(id) on delete restrict,
 nomor_urut bigint not null unique check(nomor_urut >= 1),
 nomor_lengkap text not null unique,
 created_at timestamptz not null default now(),
 primary key(distribution_id, recipient_id)
);
alter table public.organoleptic_numbers enable row level security;
revoke all on public.organoleptic_numbers from public, anon, authenticated;
revoke all on public.organoleptic_numbers from service_role;
grant select on public.organoleptic_numbers to service_role;
comment on table public.organoleptic_numbers is 'Nomor ORG permanen per distribusi dan penerima, terpisah dari SJ/BAST.';
comment on table public.counters is 'Nomor SJ, BAST dan ORG terpisah. next_number tidak direset.';
-- Prevent reusing historical numbers, including SJ-derived numbers from deleted archives.
lock table public.documents in share row exclusive mode;
insert into public.organoleptic_numbers(distribution_id,recipient_id,nomor_urut,nomor_lengkap)
select distribution_id,recipient_id,nomor_urut,regexp_replace(nomor_lengkap,'/SJ/','/ORG/','i')
from public.documents where jenis='SJ' and nomor_lengkap ~* '/SJ/';
insert into public.counters(jenis,start_number,next_number,locked)
select 'ORG', greatest(1,coalesce((select next_number from public.counters where jenis='SJ'),1),
 coalesce((select max(nomor_urut)+1 from public.organoleptic_numbers),1)),
 greatest(1,coalesce((select next_number from public.counters where jenis='SJ'),1),
 coalesce((select max(nomor_urut)+1 from public.organoleptic_numbers),1)),true;
create or replace function public.ubah_nomor_awal(p_jenis text,p_nomor_awal_baru bigint)
returns jsonb language plpgsql security definer set search_path to 'pg_catalog' as $function$
declare v_counter public.counters%rowtype; v_max_used bigint;
begin
 if p_jenis is null or p_jenis not in ('SJ','BAST','ORG') or p_nomor_awal_baru is null or p_nomor_awal_baru < 1 or p_nomor_awal_baru > 999999999 then
  raise exception using errcode='22023',message='Jenis atau nomor dokumen tidak valid.';
 end if;
 select * into v_counter from public.counters where jenis=p_jenis for update;
 if not found or not v_counter.locked then raise exception using errcode='55000',message='Counter belum siap.'; end if;
 if p_jenis='ORG' then
  select coalesce(max(nomor_urut),0) into v_max_used from public.organoleptic_numbers;
 else
  select coalesce(max(nomor_urut),0) into v_max_used from public.documents where jenis=p_jenis;
 end if;
 if p_nomor_awal_baru < v_counter.next_number or p_nomor_awal_baru <= v_max_used then
  raise exception using errcode='23505',message='Nomor ditolak: tidak boleh lebih rendah dari nomor berikutnya atau memakai ulang nomor lama.';
 end if;
 if p_nomor_awal_baru = v_counter.next_number then
  return jsonb_build_object('jenis',p_jenis,'start_number',v_counter.start_number,'next_number',v_counter.next_number,'locked',true);
 end if;
 update public.counters set start_number=p_nomor_awal_baru,next_number=p_nomor_awal_baru,updated_at=now() where jenis=p_jenis;
 insert into public.audit_log(aksi,tabel,record_key,actor,nilai_lama,nilai_baru,detail)
 values('ubah_nomor_awal','counters',p_jenis,'token',jsonb_build_object('start_number',v_counter.start_number,'next_number',v_counter.next_number),jsonb_build_object('start_number',p_nomor_awal_baru,'next_number',p_nomor_awal_baru),jsonb_build_object('jenis',p_jenis));
 return jsonb_build_object('jenis',p_jenis,'start_number',p_nomor_awal_baru,'next_number',p_nomor_awal_baru,'locked',true);
end;
$function$;
revoke execute on function public.ubah_nomor_awal(text,bigint) from public,anon,authenticated;
grant execute on function public.ubah_nomor_awal(text,bigint) to service_role;
create function public.autodoc_allocate_organoleptic(p_distribution_id uuid,p_recipient_ids uuid[])
returns jsonb language plpgsql security definer set search_path=pg_catalog as $$
declare v_id uuid; v_date date; v_code text; v_next bigint; v_number text; v_result jsonb:='{}'::jsonb;
begin
 if coalesce(cardinality(p_recipient_ids),0) not between 1 and 100 or array_position(p_recipient_ids,null) is not null or (select count(distinct id) from unnest(p_recipient_ids) as ids(id)) <> cardinality(p_recipient_ids) then
  raise exception using errcode='22023',message='Penerima tidak valid.';
 end if;
 select tanggal into v_date from public.distributions where id=p_distribution_id for key share;
 if not found then raise exception using errcode='22023',message='Distribusi tidak ditemukan.'; end if;
 select next_number into v_next from public.counters where jenis='ORG' and locked for update;
 if not found then raise exception using errcode='55000',message='Counter organoleptik belum siap.'; end if;
 foreach v_id in array p_recipient_ids loop
  select nomor_lengkap into v_number from public.organoleptic_numbers where distribution_id=p_distribution_id and recipient_id=v_id;
  if not found then
   select snapshot_json->'sppg'->>'kode_sppg' into v_code from public.documents
   where distribution_id=p_distribution_id and recipient_id=v_id order by jenis desc limit 1;
   if not found or nullif(btrim(v_code),'') is null then
    raise exception using errcode='22023',message='Dokumen penerima atau kode SPPG belum tersedia.';
   end if;
   if v_next>999999999 then raise exception using errcode='22023',message='Nomor organoleptik habis.'; end if;
   v_number:=lpad(v_next::text,greatest(3,length(v_next::text)),'0')||'/ORG/'||v_code||'/'||
    (array['I','II','III','IV','V','VI','VII','VIII','IX','X','XI','XII'])[extract(month from v_date)::int]||'/'||to_char(v_date,'YYYY');
   insert into public.organoleptic_numbers(distribution_id,recipient_id,nomor_urut,nomor_lengkap) values(p_distribution_id,v_id,v_next,v_number);
   v_next:=v_next+1;
  end if;
  v_result:=v_result||jsonb_build_object(v_id::text,v_number);
 end loop;
 update public.counters set next_number=v_next where jenis='ORG' and next_number<>v_next;
 return v_result;
end;
$$;
revoke execute on function public.autodoc_allocate_organoleptic(uuid,uuid[]) from public,anon,authenticated;
grant execute on function public.autodoc_allocate_organoleptic(uuid,uuid[]) to service_role;
commit;
