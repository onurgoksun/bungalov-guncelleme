-- Instagram asistanının müşteriye gönderdiği tesis fotoğrafları için herkese açık depo
insert into storage.buckets (id, name, public) values ('ig-foto', 'ig-foto', true) on conflict (id) do update set public = true;
select id, public from storage.buckets where id = 'ig-foto';
