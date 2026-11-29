\set ON_ERROR_STOP on
do $$
begin
 if has_table_privilege('anon','public.organoleptic_numbers','SELECT') or has_table_privilege('authenticated','public.organoleptic_numbers','SELECT') or has_table_privilege('service_role','public.organoleptic_numbers','INSERT') or has_function_privilege('anon','public.autodoc_allocate_organoleptic(uuid,uuid[])','EXECUTE') or has_function_privilege('authenticated','public.autodoc_allocate_organoleptic(uuid,uuid[])','EXECUTE') then raise exception 'privilege leak'; end if;
 if not (select relrowsecurity from pg_class where oid='public.organoleptic_numbers'::regclass) then raise exception 'RLS disabled'; end if;
 if (select next_number from public.counters where jenis='ORG')<>1077 then raise exception 'wrong initial counter'; end if;
 if not exists(select 1 from public.organoleptic_numbers where nomor_lengkap='1076/ORG/TEST/XI/2026') then raise exception 'legacy number lost'; end if;
end $$;
set role service_role;
do $$
declare d uuid:='00000000-0000-4000-8000-000000000001'; rid uuid; oldrid uuid; n jsonb;
begin
 select recipient_id into rid from public.documents where jenis='BAST';
 select recipient_id into oldrid from public.documents where jenis='SJ';
 n:=public.autodoc_allocate_organoleptic(d,array[oldrid,rid]);
 if n->>oldrid::text <> '1076/ORG/TEST/XI/2026' or n->>rid::text <> '1077/ORG/TEST/XI/2026' then raise exception 'bad allocation %',n; end if;
 if public.autodoc_allocate_organoleptic(d,array[oldrid,rid])<>n then raise exception 'reprint changed number'; end if;
 if (select next_number from public.counters where jenis='ORG')<>1078 then raise exception 'retry consumed number'; end if;
 begin perform public.ubah_nomor_awal('ORG',1077); raise exception 'lower number accepted'; exception when unique_violation then null; end;
 perform public.ubah_nomor_awal('ORG',1100);
 if (select next_number from public.counters where jenis='ORG')<>1100 then raise exception 'master numbering failed'; end if;
 if (select next_number from public.counters where jenis='SJ')<>1077 or (select next_number from public.counters where jenis='BAST')<>1079 then raise exception 'other counters changed'; end if;
 perform public.hapus_riwayat_distribusi(array[d]);
 if exists(select 1 from public.organoleptic_numbers where distribution_id=d) then raise exception 'archive cascade failed'; end if;
 if (select next_number from public.counters where jenis='ORG')<>1100 then raise exception 'counter reset after deletion'; end if;
end $$;
reset role;
