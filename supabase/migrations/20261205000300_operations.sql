create function public.check_in(p_room uuid,p_name text,p_phone text,p_id_type text,p_id_number text,p_residence text,p_nationality text,p_purpose text,p_nights integer,p_request uuid) returns uuid language plpgsql security definer set search_path='' as $$
declare r public.rooms; g uuid; s uuid;
begin
 select * into r from public.rooms where id=p_room for update;
 if not found or not private.allowed(r.lodge_id,array['RECEPTIONIST']::public.portal_role[]) then raise exception 'Forbidden' using errcode='42501'; end if;
 select id into s from public.stays where request_id=p_request and room_id=p_room and created_by=auth.uid(); if found then return s; end if;
 if r.status<>'Available' or p_nights not between 1 and 365 or nullif(trim(p_name),'') is null or nullif(trim(p_id_number),'') is null then raise exception 'Invalid check-in'; end if;
 insert into public.guests(lodge_id,full_name,phone,id_type,id_number,residence,nationality,purpose) values(r.lodge_id,p_name,p_phone,p_id_type,p_id_number,p_residence,p_nationality,p_purpose) returning id into g;
 insert into public.stays(lodge_id,room_id,guest_id,expected_out,rate,nights,created_by,request_id) values(r.lodge_id,r.id,g,now()+make_interval(days=>p_nights),r.rate,p_nights,auth.uid(),p_request) returning id into s;
 update public.rooms set status='Occupied' where id=r.id;
 insert into public.audit_logs(lodge_id,actor,action,entity_id) values(r.lodge_id,auth.uid(),'CHECK_IN',s); return s;
end $$;
create function public.record_payment(p_stay uuid,p_amount bigint,p_method text,p_request uuid) returns uuid language plpgsql security definer set search_path='' as $$
declare s public.stays; p uuid; paid bigint;
begin select * into s from public.stays where id=p_stay for update;
 if not found or not private.allowed(s.lodge_id,array['RECEPTIONIST']::public.portal_role[]) then raise exception 'Forbidden' using errcode='42501'; end if;
 select id into p from public.payments where request_id=p_request and stay_id=p_stay and amount=p_amount and method=p_method; if found then return p; end if;
 select coalesce(sum(amount),0) into paid from public.payments where stay_id=s.id;
 if p_amount<=0 or paid+p_amount>s.rate*s.nights then raise exception 'Invalid payment amount'; end if;
 insert into public.payments(lodge_id,stay_id,amount,method,received_by,request_id) values(s.lodge_id,s.id,p_amount,p_method,auth.uid(),p_request) returning id into p;
 insert into public.audit_logs(lodge_id,actor,action,entity_id) values(s.lodge_id,auth.uid(),'PAYMENT',p); return p;
end $$;
create function public.check_out(p_stay uuid) returns void language plpgsql security definer set search_path='' as $$
declare s public.stays;
begin select * into s from public.stays where id=p_stay for update;
 if not found or not private.allowed(s.lodge_id,array['RECEPTIONIST']::public.portal_role[]) then raise exception 'Forbidden' using errcode='42501'; end if;
 if s.check_out is not null then return; end if;
 update public.stays set check_out=now() where id=s.id;
 update public.rooms set status='Needs Cleaning' where id=s.room_id;
 insert into public.audit_logs(lodge_id,actor,action,entity_id) values(s.lodge_id,auth.uid(),'CHECK_OUT',s.id);
end $$;
create function public.mark_clean(p_room uuid) returns void language plpgsql security definer set search_path='' as $$
declare r public.rooms;
begin select * into r from public.rooms where id=p_room for update;
 if not found or not private.allowed(r.lodge_id,array['RECEPTIONIST']::public.portal_role[]) then raise exception 'Forbidden' using errcode='42501'; end if;
 if r.status<>'Needs Cleaning' then raise exception 'Invalid room state'; end if;
 update public.rooms set status='Available' where id=r.id;
 insert into public.audit_logs(lodge_id,actor,action,entity_id) values(r.lodge_id,auth.uid(),'ROOM_CLEAN',r.id);
end $$;
create function public.dashboard(p_from timestamptz,p_to timestamptz) returns table(lodge_id uuid,lodge_name text,rooms bigint,occupied bigint,booked_turnover numeric,cash_collected numeric,booked_nights bigint) language sql stable security definer set search_path='' as $$
 select l.id,l.name,(select count(*) from public.rooms r where r.lodge_id=l.id),(select count(*) from public.stays s where s.lodge_id=l.id and s.check_out is null),coalesce((select sum(s.rate::numeric*s.nights) from public.stays s where s.lodge_id=l.id and s.check_in>=p_from and s.check_in<p_to),0),coalesce((select sum(p.amount) from public.payments p where p.lodge_id=l.id and p.received_at>=p_from and p.received_at<p_to),0),(select coalesce(sum(s.nights),0) from public.stays s where s.lodge_id=l.id and s.check_in>=p_from and s.check_in<p_to) from public.lodges l where private.allowed(l.id,array['LODGE_OWNER','COUNCIL_OFFICER','TRA_OFFICER']::public.portal_role[]) and p_from<p_to $$;
create function public.submit_return(p_lodge uuid,p_period date,p_turnover bigint) returns uuid language plpgsql security definer set search_path='' as $$
declare r uuid;
begin if not private.allowed(p_lodge,array['LODGE_OWNER']::public.portal_role[]) then raise exception 'Forbidden' using errcode='42501'; end if;
 insert into public.returns(lodge_id,period,declared_turnover,status,submitted_at) values(p_lodge,p_period,p_turnover,'submitted_internal',now()) returning id into r;
 insert into public.audit_logs(lodge_id,actor,action,entity_id) values(p_lodge,auth.uid(),'INTERNAL_RETURN',r); return r; end $$;
revoke all on function public.check_in(uuid,text,text,text,text,text,text,text,integer,uuid) from public, anon, authenticated;
grant execute on function public.check_in(uuid,text,text,text,text,text,text,text,integer,uuid) to authenticated;
revoke all on function public.record_payment(uuid,bigint,text,uuid) from public, anon, authenticated;
grant execute on function public.record_payment(uuid,bigint,text,uuid) to authenticated;
revoke all on function public.check_out(uuid) from public, anon, authenticated;
grant execute on function public.check_out(uuid) to authenticated;
revoke all on function public.mark_clean(uuid) from public, anon, authenticated;
grant execute on function public.mark_clean(uuid) to authenticated;
revoke all on function public.dashboard(timestamptz,timestamptz) from public, anon, authenticated;
grant execute on function public.dashboard(timestamptz,timestamptz) to authenticated;
revoke all on function public.submit_return(uuid,date,bigint) from public, anon, authenticated;
grant execute on function public.submit_return(uuid,date,bigint) to authenticated;
