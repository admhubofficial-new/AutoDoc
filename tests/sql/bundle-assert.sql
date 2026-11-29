\set ON_ERROR_STOP on
insert into public.distributions(id,tanggal) values('00000000-0000-4000-8000-000000000002','2026-12-01');
do $$
declare r1 uuid; r2 uuid; d uuid:='00000000-0000-4000-8000-000000000002'; n bigint; j jsonb; j2 jsonb;
begin
 select id into r1 from public.recipients where aktif order by urutan,id limit 1;
 select id into r2 from public.recipients where aktif order by urutan,id offset 1 limit 1;
 select max(next_number) into n from public.counters;
 perform set_config('role','service_role',true);
 j:=public.autodoc_issue_recipient_bundle(d,r1,array['BAST','SJ','ORG'],'{"sppg":{"kode_sppg":"TEST"}}');
 if jsonb_array_length(j)<>3 or exists(select 1 from jsonb_array_elements(j) x where (x->>'nomor_urut')::bigint<>n) then raise exception 'bundle mismatch %',j; end if;
 j2:=public.autodoc_issue_recipient_bundle(d,r2,array['BAST','SJ','ORG'],'{"sppg":{"kode_sppg":"TEST"}}');
 if exists(select 1 from jsonb_array_elements(j2) x where (x->>'nomor_urut')::bigint<>n+1) then raise exception 'next bundle mismatch %',j2; end if;
 perform public.autodoc_issue_recipient_bundle(d,r1,array['BAST','SJ','ORG'],'{"sppg":{"kode_sppg":"TEST"}}');
 if exists(select 1 from public.counters where next_number<>n+2) then raise exception 'retry increments counter'; end if;
 perform public.autodoc_set_bundle_number(n+20);
 if exists(select 1 from public.counters where next_number<>n+20) then raise exception 'master not synchronized'; end if;
end $$;
