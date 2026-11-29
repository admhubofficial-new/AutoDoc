\set ON_ERROR_STOP on
update public.counters set start_number=1000,next_number=1077,locked=true where jenis='SJ';
update public.counters set start_number=1000,next_number=1079,locked=true where jenis='BAST';
insert into public.distributions(id,tanggal) values('00000000-0000-4000-8000-000000000001','2026-11-29');
insert into public.documents(distribution_id,recipient_id,jenis,nomor_urut,nomor_lengkap,snapshot_json)
select '00000000-0000-4000-8000-000000000001',id,'SJ',1076,'1076/SJ/TEST/XI/2026','{"sppg":{"kode_sppg":"TEST"}}' from public.recipients order by urutan,id limit 1;
insert into public.documents(distribution_id,recipient_id,jenis,nomor_urut,nomor_lengkap,snapshot_json)
select '00000000-0000-4000-8000-000000000001',id,'BAST',1078,'1078/BAST/TEST/XI/2026','{"sppg":{"kode_sppg":"TEST"}}' from public.recipients order by urutan,id offset 1 limit 1;
