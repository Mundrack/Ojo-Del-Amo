select jobname, schedule, active, username from cron.job where jobname = 'reservations-closeout-daily';
select public.reservations_closeout_daily() as first_run;
select public.reservations_closeout_daily() as second_run;
select error, count(*) from public.uninvoiced_sales group by 1;
select jobname, left(message, 120) as msg from public.automation_notices where jobname = 'reservations-closeout-daily';
select status, count(*) from public.reservations group by 1;
