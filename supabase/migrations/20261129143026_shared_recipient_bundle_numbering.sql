-- Shared sequence for future recipient bundles; preserve every historical issued number.
begin;
set local lock_timeout='5s';
create function public.autodoc_set_bundle_number(p_next bigint)
returns jsonb language plpgsql security definer set search_path=pg_catalog as $$
declare v_next bigint;
begin
 perform jenis from public.counters where jenis in ('BAST','ORG','SJ') order by jenis for update;
 select max(next_number) into v_next from public.counters where jenis in ('BAST','ORG','SJ');
 if p_next is null or p_next<v_next or p_next>999999999 then raise exception using errcode='22023',message='Nomor paket tidak boleh mundur.'; end if;
 if p_next>v_next then update public.counters set start_number=p_next,next_number=p_next where jenis in ('BAST','ORG','SJ'); end if;
 return jsonb_build_object('next_number',p_next);
end $$;
revoke all on function public.autodoc_set_bundle_number(bigint) from public,anon,authenticated;
grant execute on function public.autodoc_set_bundle_number(bigint) to service_role;
create function public.autodoc_issue_recipient_bundle(p_distribution_id uuid,p_recipient_id uuid,p_kinds text[],p_snapshot_json jsonb)
returns jsonb language plpgsql security definer set search_path=pg_catalog as $$
declare v_date date; v_code text; v_next bigint; v_num bigint; v_kind text; v_full text; v_id uuid; v_doc public.documents%rowtype; v_org public.organoleptic_numbers%rowtype; v_result jsonb:='[]'::jsonb; v_snapshot jsonb;
begin
 if coalesce(cardinality(p_kinds),0) not between 1 and 3 or array_position(p_kinds,null) is not null or exists(select 1 from unnest(p_kinds) k where k not in ('BAST','SJ','ORG')) or (select count(distinct k) from unnest(p_kinds) k)<>cardinality(p_kinds) then raise exception using errcode='22023',message='Jenis dokumen tidak valid.'; end if;
 select tanggal into v_date from public.distributions where id=p_distribution_id for key share;
 if not found then raise exception using errcode='P0002',message='Distribusi tidak ditemukan.'; end if;
 perform jenis from public.counters where jenis in ('BAST','ORG','SJ') order by jenis for update;
 if (select count(*) from public.counters where jenis in ('BAST','ORG','SJ') and locked)<>3 then raise exception using errcode='55000',message='Counter belum siap.'; end if;
 select max(next_number) into v_next from public.counters where jenis in ('BAST','ORG','SJ');
 select nomor_urut,snapshot_json into v_num,v_snapshot from public.documents where distribution_id=p_distribution_id and recipient_id=p_recipient_id order by case jenis when 'SJ' then 0 else 1 end limit 1;
 if v_num is null then select nomor_urut into v_num from public.organoleptic_numbers where distribution_id=p_distribution_id and recipient_id=p_recipient_id; end if;
 if v_num is null then v_num:=v_next; end if;
 if v_num>999999999 then raise exception using errcode='22023',message='Nomor paket habis.'; end if;
 v_snapshot:=coalesce(v_snapshot,p_snapshot_json);
 if v_snapshot is null or jsonb_typeof(v_snapshot)<>'object' then raise exception using errcode='22023',message='Snapshot tidak tersedia.'; end if;
 if not exists(select 1 from public.recipients where id=p_recipient_id and aktif) and not exists(select 1 from public.documents where distribution_id=p_distribution_id and recipient_id=p_recipient_id) then raise exception using errcode='P0002',message='Penerima tidak tersedia.'; end if;
 v_code:=nullif(btrim(v_snapshot->'sppg'->>'kode_sppg'),'');
 if v_code is null then raise exception using errcode='22023',message='Kode SPPG belum tersedia.'; end if;
 foreach v_kind in array p_kinds loop
  v_full:=lpad(v_num::text,greatest(3,length(v_num::text)),'0')||'/'||v_kind||'/'||v_code||'/'||public.romawi_bulan(v_date)||'/'||extract(year from v_date)::int;
  if v_kind='ORG' then
   select * into v_org from public.organoleptic_numbers where distribution_id=p_distribution_id and recipient_id=p_recipient_id;
   if found then v_result:=v_result||jsonb_build_array(jsonb_build_object('jenis','ORG','nomor_lengkap',v_org.nomor_lengkap,'nomor_urut',v_org.nomor_urut,'reused',true)); continue; end if;
   insert into public.organoleptic_numbers(distribution_id,recipient_id,nomor_urut,nomor_lengkap) values(p_distribution_id,p_recipient_id,v_num,v_full);
   v_result:=v_result||jsonb_build_array(jsonb_build_object('jenis','ORG','nomor_urut',v_num,'nomor_lengkap',v_full,'reused',false));
  else
   select * into v_doc from public.documents where distribution_id=p_distribution_id and recipient_id=p_recipient_id and jenis=v_kind;
   if found then v_result:=v_result||jsonb_build_array(jsonb_build_object('jenis',v_kind,'document_id',v_doc.id,'nomor_lengkap',v_doc.nomor_lengkap,'nomor_urut',v_doc.nomor_urut,'status',v_doc.status,'reused',true)); continue; end if;
   insert into public.documents(distribution_id,recipient_id,jenis,nomor_urut,nomor_lengkap,snapshot_json) values(p_distribution_id,p_recipient_id,v_kind,v_num,v_full,v_snapshot) returning id into v_id;
   v_result:=v_result||jsonb_build_array(jsonb_build_object('jenis',v_kind,'document_id',v_id,'nomor_lengkap',v_full,'nomor_urut',v_num,'status','dibuat','reused',false));
  end if;
 end loop;
 update public.counters set next_number=greatest(v_next,v_num+1) where jenis in ('BAST','ORG','SJ') and next_number<>greatest(v_next,v_num+1);
 return v_result;
end $$;
revoke all on function public.autodoc_issue_recipient_bundle(uuid,uuid,text[],jsonb) from public,anon,authenticated;
grant execute on function public.autodoc_issue_recipient_bundle(uuid,uuid,text[],jsonb) to service_role;
-- Legacy print action also uses the recipient's already-issued number, without renumbering old documents.
create or replace function public.autodoc_allocate_organoleptic(p_distribution_id uuid,p_recipient_ids uuid[])
returns jsonb language plpgsql security definer set search_path=pg_catalog as $$
declare v_id uuid; v_result jsonb:='{}'; v_row jsonb;
begin
 if coalesce(cardinality(p_recipient_ids),0) not between 1 and 100 or array_position(p_recipient_ids,null) is not null or (select count(distinct i) from unnest(p_recipient_ids) i)<>cardinality(p_recipient_ids) then raise exception using errcode='22023',message='Penerima tidak valid.'; end if;
 foreach v_id in array p_recipient_ids loop
  v_row:=public.autodoc_issue_recipient_bundle(p_distribution_id,v_id,array['ORG'],null)->0;
  v_result:=v_result||jsonb_build_object(v_id::text,v_row->>'nomor_lengkap');
 end loop;
 return v_result;
end $$;
revoke all on function public.autodoc_allocate_organoleptic(uuid,uuid[]) from public,anon,authenticated;
grant execute on function public.autodoc_allocate_organoleptic(uuid,uuid[]) to service_role;
-- Align all high-water marks without reusing or resetting any number.
update public.counters set next_number=(select max(next_number) from public.counters where jenis in ('BAST','ORG','SJ')) where jenis in ('BAST','ORG','SJ');
commit;
