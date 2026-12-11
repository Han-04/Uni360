create or replace function uni360_private.corrective_alert_admins(target uuid, alert_title text, incident_title text)
returns void language sql set search_path = '' as $$
  insert into maintenance_api.corrective_notification(recipient_id, incident_id, title, incident_title)
  select a.user_id, target, alert_title, incident_title
  from public.account a
  where a.is_active and a.role in ('administrator', 'super_administrator')
    and not exists (
      select 1 from maintenance_api.corrective_notification n
      where n.recipient_id = a.user_id and n.incident_id = target
        and n.created_at >= transaction_timestamp()
        and n.title in (alert_title, case
          when alert_title = 'Repair escalation needs review' then 'Escalated'
          else alert_title
        end)
    );
$$;
