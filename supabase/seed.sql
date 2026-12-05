-- Fictional demo businesses only. No real taxpayer verification.
insert into public.lodges(name,owner_name,region,district,council,ward,street,tin,license_no) values
('Mlimani View Lodge','Grace Mushi','Dar es Salaam','Kinondoni','Kinondoni','Sinza','Mori','900-000-001','DEMO-001'),
('Karibu Guest House','Hamisi Juma','Dar es Salaam','Ilala','Ilala','Kariakoo','Msimbazi','900-000-002','DEMO-002'),
('Safina Mini Hotel','Fatma Ally','Dar es Salaam','Ilala','Ilala','Ilala','Mchikichini','900-000-003','DEMO-003'),
('Highlands Rest Inn','Emmanuel Kihwele','Njombe','Makambako','Makambako','Kivavi','Kivavi','900-000-004','DEMO-004'),
('Pwani Breeze Lodge','Mwanaisha Omari','Dar es Salaam','Kigamboni','Kigamboni','Kigamboni','Mjimwema','900-000-005','DEMO-005'),
('Dodoma Central Inn','Neema Msuya','Dodoma','Dodoma','Dodoma','Central','Central','900-000-006','DEMO-006');
insert into public.rooms(lodge_id,number,room_type,rate) select l.id,(100+n)::text,case when n<=4 then 'Single' when n<=8 then 'Double' else 'Deluxe' end,case when n<=4 then 25000 when n<=8 then 40000 else 60000 end from public.lodges l cross join generate_series(1,10) n;
