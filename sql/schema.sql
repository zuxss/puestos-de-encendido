-- Registro de Puestos de Encendido — esquema Supabase
-- Ya aplicado en Supabase (proyecto tasmmoifcgcychhhnqyk) el 2026-12-15.

create extension if not exists postgis with schema extensions;

-- ── Listas fijas ─────────────────────────────────────────────
create type estado_puesto as enum (
  'OPTIMO', 'BUENO', 'DEPLORABLE', 'FALTA TAPA',
  'LLAVES SUELTAS', 'NECESITA MANTENIMIENTO'
);

create type tipo_intervencion as enum (
  'Ajuste de llaves', 'Limpieza', 'Cambio de llave', 'Cambio de contactor',
  'Colocación de tapa', 'Reemplazo de puesto', 'Reparación de conexiones',
  'Inspección'                                      -- sin trabajo: solo registra el estado observado
);

-- ── Tablas ───────────────────────────────────────────────────
create table operarios (
  codigo text primary key check (codigo ~ '^C[0-9]+$' or codigo = 'OTROS'),
  nombre text not null
);

-- OTROS: alguien fuera de la lista; su nombre va en el detalle de la intervención.
insert into operarios (codigo, nombre) values
  ('C1', 'PEÑALVA'), ('C2', 'ALARCON'), ('C3', 'AGUERO F'), ('C4', 'CONTRERAS'),
  ('C5', 'CAJAL D'), ('C6', 'MOYANO'), ('C7', 'ALDERETE E'), ('C8', 'ALDERETE R'),
  ('C9', 'CANCINO'), ('C10', 'MONTENEGRO'), ('C11', 'AMAYA'), ('C12', 'GUTIERREZ A'),
  ('OTROS', 'OTROS');

create table zonas (
  codigo text primary key check (codigo in ('N', 'O', 'E', 'CE')),
  nombre text not null,
  geom   extensions.geography(multipolygon, 4326) not null
);

create table puestos (
  id        text primary key,                       -- N-001, CE-001: lo genera la base
  zona      text not null references zonas(codigo), -- la calcula la base desde la ubicación
  direccion text not null,
  ubicacion extensions.geography(point, 4326) not null,
  estado    estado_puesto not null,
  foto      text,                                   -- ruta en Storage; foto nueva reemplaza
  creado_en timestamptz not null default now()
);

create table intervenciones (
  id           bigint generated always as identity primary key,
  puesto_id    text not null references puestos(id),
  fecha        date not null,
  operario     text not null references operarios(codigo),
  tipo         tipo_intervencion not null,
  detalle      text,
  estado_nuevo estado_puesto                        -- vacío = no cambia el estado
);

create index on intervenciones (puesto_id, fecha);

-- ── Zona e ID automáticos: N-001, O-001, E-001, CE-001 ───────
-- La zona sale de la ubicación. Si el punto cae fuera de todas (borde de un polígono),
-- toma la más cercana hasta 1 km; más lejos se rechaza (probable error de GPS).
create function generar_id_puesto() returns trigger language plpgsql as $$
declare n int;
begin
  select codigo into new.zona from zonas
  where extensions.st_dwithin(geom, new.ubicacion, 1000)
  order by extensions.st_distance(geom, new.ubicacion)
  limit 1;
  if new.zona is null then
    raise exception 'La ubicación está a más de 1 km de cualquier zona';
  end if;

  perform pg_advisory_xact_lock(hashtext(new.zona)); -- evita IDs repetidos si cargan dos a la vez
  select coalesce(max(split_part(id, '-', 2)::int), 0) + 1 into n
  from puestos where zona = new.zona;
  if n > 999 then
    raise exception 'La zona % no tiene más números disponibles', new.zona;
  end if;
  new.id := new.zona || '-' || lpad(n::text, 3, '0');
  return new;
end $$;

create trigger puesto_id before insert on puestos
for each row execute function generar_id_puesto();

-- ── El ID no cambia nunca ────────────────────────────────────
create function id_fijo() returns trigger language plpgsql as $$
begin
  raise exception 'El ID de un puesto no se puede modificar';
end $$;

create trigger puesto_id_fijo before update of id on puestos
for each row when (new.id is distinct from old.id) execute function id_fijo();

-- ── Una intervención con estado nuevo actualiza el puesto ────
-- No pisa el estado si ya hay una intervención con fecha posterior que lo cambió.
create function aplicar_estado() returns trigger language plpgsql as $$
begin
  if new.estado_nuevo is not null and not exists (
    select 1 from intervenciones
    where puesto_id = new.puesto_id
      and estado_nuevo is not null
      and fecha > new.fecha
  ) then
    update puestos set estado = new.estado_nuevo where id = new.puesto_id;
  end if;
  return new;
end $$;

create trigger intervencion_estado after insert on intervenciones
for each row execute function aplicar_estado();

-- search_path fijo en las funciones (recomendación de seguridad de Supabase)
alter function generar_id_puesto() set search_path = public, extensions;
alter function id_fijo()           set search_path = public, extensions;
alter function aplicar_estado()    set search_path = public, extensions;

-- ── Acceso: solo usuarios logueados ──────────────────────────
alter table zonas          enable row level security;
alter table operarios      enable row level security;
alter table puestos        enable row level security;
alter table intervenciones enable row level security;

create policy internos on zonas for select to authenticated using (true);
create policy internos on operarios      for all to authenticated using (true) with check (true);
create policy internos on puestos        for all to authenticated using (true) with check (true);
create policy internos on intervenciones for all to authenticated using (true) with check (true);

-- ── Polígonos de zonas (generados desde el KML corregido) ────
insert into zonas (codigo, nombre, geom) values ('N', 'Norte', extensions.st_multi(extensions.st_geomfromtext('POLYGON ((-65.218902 -26.786751799999994, -65.2171264 -26.786783799999995, -65.2154634 -26.787613900000004, -65.2139721 -26.790091299999993, -65.2129742 -26.790870299999998, -65.2051955 -26.7926069, -65.2052662 -26.791686599999995, -65.1984581 -26.792087299999995, -65.1949682 -26.793647499999995, -65.1916501 -26.7941348, -65.1877233 -26.7951503, -65.1861032 -26.795255799999996, -65.184864 -26.7946189, -65.182914 -26.7922893, -65.1815958 -26.7921205, -65.1795634 -26.792859699999994, -65.1768013 -26.792564399999996, -65.1760932 -26.791434300000002, -65.1750632 -26.790553199999998, -65.1731321 -26.789652800000002, -65.1697633 -26.789346200000004, -65.167403 -26.790514700000003, -65.1646564 -26.793464399999998, -65.1623819 -26.796979099999994, -65.169892 -26.795844300000002, -65.1695058 -26.7994594, -65.1690337 -26.8021025, -65.1691184 -26.803122399999996, -65.1623807 -26.80461620000001, -65.160555 -26.814392, -65.1651136 -26.823569400000004, -65.1738199 -26.8366004, -65.17648556549425 -26.836064520458052, -65.17648081617095 -26.83604550879333, -65.17653985136442 -26.835953995133664, -65.17655866365172 -26.83593172113263, -65.1766019488025 -26.835922550526416, -65.19644634076991 -26.831911560300696, -65.19654248431357 -26.83177633117341, -65.1965668112707 -26.831771624559774, -65.19656151230949 -26.831749581335618, -65.19658599549794 -26.831744605682964, -65.19658051250939 -26.83172289164417, -65.19673403096141 -26.83150484328617, -65.19394387023043 -26.819897701547784, -65.194097832952 -26.819683257062973, -65.1941223386608 -26.81967851602959, -65.19411705513556 -26.81965653151539, -65.1941416206034 -26.819651748703063, -65.19415595589622 -26.819598749169295, -65.21510750894572 -26.815517783115233, -65.21516148748154 -26.815528262462596, -65.21534259912302 -26.815630644330962, -65.21834518313541 -26.827559497982055, -65.21858239725343 -26.827693339657728, -65.2185884374091 -26.82771547532814, -65.21861276311576 -26.827710132663935, -65.21861774405969 -26.827732186403047, -65.21864338902411 -26.827727524444597, -65.21869552554828 -26.8277572734846, -65.2476004423912 -26.82169222849466, -65.24762260778266 -26.82168718989783, -65.24753590031973 -26.821354466374547, -65.2647072 -26.817578099999995, -65.26171799748003 -26.807733513472755, -65.261718 -26.806560099999995, -65.2568373 -26.791976899999998, -65.2493945 -26.783917499999994, -65.2404222 -26.786281499999994, -65.22211468759546 -26.78960086831997, -65.2219973 -26.7891842, -65.2203343 -26.7876775, -65.218902 -26.786751799999994))', 4326))::extensions.geography);
insert into zonas (codigo, nombre, geom) values ('O', 'Oeste', extensions.st_multi(extensions.st_geomfromtext('POLYGON ((-65.2336669 -26.8635338, -65.23413675646314 -26.86441837304827, -65.2341065053565 -26.864518203126316, -65.23407454259973 -26.864564223651705, -65.23408289106163 -26.8645853263496, -65.23406340405339 -26.864599218819134, -65.2340744088764 -26.864611635326387, -65.23363369267851 -26.86599088143397, -65.23152125494858 -26.86757106254999, -65.23093019127899 -26.868776769622254, -65.23087840502546 -26.868913070430832, -65.2308627095609 -26.869048588421002, -65.23086547620217 -26.870297005945837, -65.23099622892002 -26.87442412496819, -65.23099167832751 -26.87557579221245, -65.23100214404667 -26.875594974087026, -65.23099160178349 -26.875620904868356, -65.23100248306574 -26.87564000881466, -65.2309915082137 -26.875666017917585, -65.23100284036695 -26.875685043881894, -65.23099139536706 -26.875711131412146, -65.23100321843474 -26.875730079334915, -65.23099126057728 -26.87575624541368, -65.23100362022504 -26.875775115228674, -65.23099110066278 -26.875801359995716, -65.23100404928286 -26.8758201516291, -65.23099091179559 -26.87584647524676, -65.23100450989658 -26.8758651886159, -65.23099068932862 -26.875891591274222, -65.2310050073036 -26.875910226286457, -65.2309904275641 -26.875936708209796, -65.23100554796832 -26.875955264760943, -65.23099011943883 -26.875981826216737, -65.23100613996378 -26.87600030418948, -65.23098975608914 -26.876026945499948, -65.23100679350514 -26.876045344761952, -65.23098932623813 -26.87607206632009, -65.23100752171085 -26.876090386722264, -65.23098881531436 -26.876117189013957, -65.23100834171275 -26.876135430388942, -65.23098820415397 -26.87616231402453, -65.23100927631818 -26.876180476185993, -65.23098746703684 -26.87620744194633, -65.23101035657231 -26.87622552469062, -65.23098656862032 -26.876252573596272, -65.2310106975449 -26.876269909743144, -65.23101065894588 -26.87627157932556, -65.23098760872674 -26.876295480970324, -65.2310096921599 -26.87631339719302, -65.23098884182666 -26.876338382367198, -65.23100868301769 -26.876357047181454, -65.23100847251952 -26.876366152186822, -65.23099008099335 -26.876381494760178, -65.23100767012987 -26.876400859206292, -65.23100738779353 -26.876413071546104, -65.23099132635339 -26.87642482255026, -65.231006 -26.876473099999995, -65.2410483 -26.87455909999999, -65.2403617 -26.8728747, -65.26207680000002 -26.8683575, -65.2616691 -26.863495499999996, -65.2637934 -26.862997799999995, -65.2707671 -26.859915900000004, -65.2704774 -26.856728500000003, -65.2712553 -26.85515400000001, -65.2723952 -26.8542423, -65.2743505 -26.851071599999994, -65.2729342 -26.848171099999995, -65.2704022 -26.8463188, -65.2684925 -26.8433824, -65.267055 -26.839699400000008, -65.2694153 -26.837756, -65.2702306 -26.83378309999999, -65.2695118 -26.8306334, -65.2647376 -26.8186176, -65.24770935571763 -26.822020066404733, -65.24762260778266 -26.82168718989783, -65.21869552554828 -26.8277572734846, -65.21869051788242 -26.827810793823335, -65.22140504559097 -26.8396514500174, -65.22148645758728 -26.839697580102733, -65.22149194293823 -26.839719836369014, -65.22151469298139 -26.839715324273765, -65.22151981211269 -26.839737373878158, -65.22154405385848 -26.839732844869303, -65.22168815925097 -26.839816000685715, -65.22169411675863 -26.83984024814705, -65.2230906207534 -26.845798700213464, -65.2254060465716 -26.856179018379663, -65.2254358359673 -26.856265679325144, -65.22568783874792 -26.856666093847775, -65.23071290025545 -26.860143654900508, -65.23133240428258 -26.860702510225412, -65.23354496462446 -26.863403878892704, -65.2336669 -26.8635338))', 4326))::extensions.geography);
insert into zonas (codigo, nombre, geom) values ('E', 'Este', extensions.st_multi(extensions.st_geomfromtext('POLYGON ((-65.23367396432093 -26.863551657112936, -65.23133240428258 -26.860702510225412, -65.23071290025545 -26.860143654900508, -65.22568783874792 -26.856666093847775, -65.22545701995462 -26.856307948402513, -65.2254060465716 -26.856179018379663, -65.2230906207534 -26.845798700213464, -65.22169411675863 -26.83984024814705, -65.22168815925097 -26.839816000685715, -65.22154405385848 -26.839732844869303, -65.22151981211269 -26.839737373878158, -65.22151469298139 -26.839715324273758, -65.22149194293823 -26.839719836369014, -65.22148645758728 -26.839697580102733, -65.22140504559097 -26.8396514500174, -65.22135011545387 -26.83972529425158, -65.22132771041022 -26.83972936739233, -65.22133269257807 -26.83975142093625, -65.2213081906468 -26.839756280455223, -65.22131346342996 -26.839777674376975, -65.22125533429592 -26.839858137488417, -65.22122815799054 -26.839863909264725, -65.2006192414748 -26.843950690144528, -65.20051498127069 -26.843945301236822, -65.20035682324324 -26.843870156474434, -65.19729034983948 -26.83182451543688, -65.19703121172752 -26.83167693137935, -65.19702573388248 -26.83165523804656, -65.19700220932738 -26.8316600189584, -65.19699692452208 -26.83163803465416, -65.19697212977736 -26.831642831788407, -65.19673425841117 -26.831506657811655, -65.19658051250939 -26.83172289164417, -65.19658599549794 -26.831744605682964, -65.19656151230949 -26.831749581335618, -65.1965668112707 -26.831771624559774, -65.19654248431357 -26.83177633117341, -65.19644634076991 -26.831911560300696, -65.1766019488025 -26.835922550526416, -65.17655866365172 -26.83593172113263, -65.17648081617095 -26.83604550879333, -65.17648556549425 -26.836064520458052, -65.17646103400186 -26.836069452280213, -65.1777967 -26.8411389, -65.1808223 -26.846193299999996, -65.1831789 -26.853295299999996, -65.1862901 -26.859593400000005, -65.1894296 -26.863046600000004, -65.19301640000002 -26.864485999999996, -65.1966891 -26.867456599999997, -65.1969648 -26.868029999999997, -65.1981143 -26.87281769999999, -65.2033569 -26.8771099, -65.2068737 -26.876142399999992, -65.2148541 -26.886773299999994, -65.21871660000001 -26.890198999999996, -65.2253845 -26.893850399999994, -65.2261999 -26.8924151, -65.228764 -26.8887359, -65.2295258 -26.887487300000004, -65.2305538 -26.886468999999995, -65.2309722 -26.885646100000006, -65.231219 -26.884344600000002, -65.23099257803679 -26.876468370261687, -65.231006653508 -26.876444832767447, -65.23099132635339 -26.87642482255026, -65.23100767012987 -26.876400859206292, -65.23099008099335 -26.876381494760178, -65.23100868301769 -26.876357047181454, -65.23098884182666 -26.876338382367198, -65.2310096921599 -26.87631339719302, -65.23098760872674 -26.876295480970324, -65.2310106975449 -26.876269909743144, -65.23098656862032 -26.876252573596272, -65.23101035657231 -26.87622552469062, -65.23098746703684 -26.87620744194633, -65.23100927631818 -26.876180476185993, -65.23098820415397 -26.87616231402453, -65.23100834171275 -26.876135430388942, -65.23098881531436 -26.876117189013957, -65.23100752171085 -26.876090386722264, -65.23098932623813 -26.87607206632009, -65.23100679350514 -26.876045344761952, -65.23098975608914 -26.876026945499948, -65.23100613996378 -26.87600030418948, -65.23099011943883 -26.875981826216737, -65.23100554796832 -26.875955264760943, -65.2309904275641 -26.875936708209796, -65.2310050073036 -26.875910226286457, -65.23099068932862 -26.875891591274222, -65.23100450989658 -26.8758651886159, -65.23099091179559 -26.87584647524676, -65.23100404928286 -26.8758201516291, -65.23099110066278 -26.875801359995716, -65.23100362022504 -26.875775115228674, -65.23099126057728 -26.87575624541368, -65.23100321843474 -26.875730079334915, -65.23099139536706 -26.875711131412146, -65.23100284036695 -26.875685043881894, -65.2309915082137 -26.875666017917585, -65.23100248306574 -26.87564000881466, -65.23099160178349 -26.875620904868356, -65.23100214404667 -26.875594974087026, -65.23099167832751 -26.87557579221245, -65.23099622892002 -26.87442412496819, -65.23086547620217 -26.870297005945837, -65.23086393128665 -26.869003502736625, -65.23090891911501 -26.86882229020632, -65.23152125494858 -26.86757106254999, -65.23363369267851 -26.86599088143397, -65.2340744088764 -26.864611635326387, -65.23406340405339 -26.864599218819134, -65.23408289106163 -26.8645853263496, -65.23407454259973 -26.864564223651705, -65.2341065053565 -26.864518203126316, -65.23413675646314 -26.86441837304827, -65.23368641480577 -26.863583129295744, -65.23366416263038 -26.86356585961305, -65.23367396432093 -26.863551657112936))', 4326))::extensions.geography);
insert into zonas (codigo, nombre, geom) values ('CE', 'Centro', extensions.st_multi(extensions.st_geomfromtext('POLYGON ((-65.22132771041022 -26.83972936739232, -65.22135011545387 -26.83972529425158, -65.22140504559097 -26.8396514500174, -65.21869051788242 -26.827810793823335, -65.21869552554828 -26.8277572734846, -65.21864338902411 -26.827727524444597, -65.21861774405969 -26.827732186403047, -65.21861276311576 -26.827710132663935, -65.2185884374091 -26.82771547532814, -65.21858239725343 -26.827693339657728, -65.21834518313541 -26.827559497982055, -65.21534259912302 -26.815630644330962, -65.21516148748154 -26.815528262462596, -65.21510750894572 -26.815517783115233, -65.19415595589622 -26.819598749169295, -65.1941416206034 -26.819651748703063, -65.19411705513556 -26.81965653151539, -65.1941223386608 -26.81967851602959, -65.194097832952 -26.819683257062973, -65.1939438655231 -26.819897660807097, -65.19673425841117 -26.831506657811655, -65.19697212977736 -26.831642831788407, -65.19699692452208 -26.83163803465416, -65.19700220932738 -26.8316600189584, -65.19702573388248 -26.83165523804656, -65.19703121172752 -26.83167693137935, -65.19729034983948 -26.83182451543688, -65.20035682324324 -26.843870156474434, -65.20051498127069 -26.843945301236822, -65.2006192414748 -26.843950690144528, -65.22125533429592 -26.839858137488417, -65.22131346342996 -26.839777674376975, -65.2213081906468 -26.839756280455223, -65.22133269257807 -26.839751420936246, -65.22132771041022 -26.83972936739232))', 4326))::extensions.geography);

-- ── Permisos: logueados leen todo, cargan y editan; no borran ─
grant select on zonas, operarios to authenticated;
grant select, insert, update on puestos, intervenciones to authenticated;
grant usage on all sequences in schema public to authenticated;

-- ── Para la app (app/puestos.html) ───────────────────────────
-- Fotos: bucket privado, solo usuarios logueados
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('fotos', 'fotos', false, 2097152, array['image/jpeg']);

create policy "fotos internos" on storage.objects for all to authenticated
  using (bucket_id = 'fotos') with check (bucket_id = 'fotos');

-- Vistas: coordenadas legibles y zonas en GeoJSON. Respetan RLS.
create view puestos_mapa with (security_invoker = true) as
select p.id, p.zona, p.direccion, p.estado, p.foto, p.creado_en,
       extensions.st_y(p.ubicacion::extensions.geometry) as lat,
       extensions.st_x(p.ubicacion::extensions.geometry) as lng,
       (select max(fecha) from intervenciones i where i.puesto_id = p.id) as ultima_intervencion
from puestos p;

create view zonas_geo with (security_invoker = true) as
select codigo, nombre, extensions.st_asgeojson(geom)::json as geojson from zonas;

grant select on puestos_mapa, zonas_geo to authenticated;

-- ── Vista pública (sin login): mapa, listado e intervenciones. Solo lectura ──
-- Incluye ver fotos; no incluye la tabla de operarios (nombres).
create policy publico on zonas          for select to anon using (true);
create policy publico on puestos        for select to anon using (true);
create policy publico on intervenciones for select to anon using (true);
grant select on zonas, puestos, intervenciones, zonas_geo, puestos_mapa to anon;
create policy "fotos publico lectura" on storage.objects for select to anon
  using (bucket_id = 'fotos');

-- ── Endurecimiento (chequeo de seguridad 2026-12-15) ─────────
-- Quita permisos de más que Supabase da por defecto (TRUNCATE salta RLS).
revoke truncate, trigger, references on all tables in schema public from anon, authenticated;
-- Tablas nuevas: sin permisos para anon/authenticated hasta darlos explícitamente.
alter default privileges in schema public revoke all on tables from anon, authenticated;
alter default privileges in schema public revoke all on functions from anon, authenticated, public;
-- Funciones de trigger: nadie las llama directamente.
revoke execute on function generar_id_puesto(), id_fijo(), aplicar_estado() from anon, authenticated, public;

-- Fotos: con login se suben y reemplazan, pero no se borran.
drop policy "fotos internos" on storage.objects;
create policy "fotos internos leer"   on storage.objects for select to authenticated using (bucket_id = 'fotos');
create policy "fotos internos subir"  on storage.objects for insert to authenticated with check (bucket_id = 'fotos');
create policy "fotos internos cambiar" on storage.objects for update to authenticated using (bucket_id = 'fotos') with check (bucket_id = 'fotos');

-- ── Estado para puestos importados sin relevar (2026-12-16) ──
alter type estado_puesto add value if not exists 'SIN RELEVAR';

-- ── Editar y eliminar puestos ─────────────────────────────
-- Al borrar un puesto se borran sus intervenciones; la foto la borra la app.
alter table intervenciones drop constraint intervenciones_puesto_id_fkey,
  add constraint intervenciones_puesto_id_fkey foreign key (puesto_id) references puestos(id) on delete cascade;
grant delete on puestos, intervenciones to authenticated;
create policy "fotos internos borrar" on storage.objects for delete to authenticated using (bucket_id = 'fotos');

-- Último número usado por zona: un ID borrado no se reutiliza nunca.
create table ultimo_id (zona text primary key references zonas(codigo), n int not null);
insert into ultimo_id select zona, max(split_part(id, '-', 2)::int) from puestos group by zona;
alter table ultimo_id enable row level security;
create policy internos on ultimo_id for all to authenticated using (true) with check (true);
grant select, insert, update on ultimo_id to authenticated;

create or replace function generar_id_puesto() returns trigger
language plpgsql set search_path = public, extensions as $$
declare n int;
begin
  select codigo into new.zona from zonas
  where extensions.st_dwithin(geom, new.ubicacion, 1000)
  order by extensions.st_distance(geom, new.ubicacion)
  limit 1;
  if new.zona is null then
    raise exception 'La ubicación está a más de 1 km de cualquier zona';
  end if;

  insert into ultimo_id as u (zona, n) values (new.zona, 1)
  on conflict (zona) do update set n = u.n + 1      -- bloquea la fila: sin IDs repetidos
  returning u.n into n;
  if n > 999 then
    raise exception 'La zona % no tiene más números disponibles', new.zona;
  end if;
  new.id := new.zona || '-' || lpad(n::text, 3, '0');
  return new;
end $$;

-- ── Solo 4 estados + tamaño del gabinete ──────────────────
-- Estado vacío (null) = todavía sin estado (los 115 importados de la planilla).
drop view puestos_mapa;
alter table puestos alter column estado drop not null;
update puestos set estado = null where estado in ('SIN RELEVAR', 'LLAVES SUELTAS', 'NECESITA MANTENIMIENTO');
update intervenciones set estado_nuevo = null where estado_nuevo in ('SIN RELEVAR', 'LLAVES SUELTAS', 'NECESITA MANTENIMIENTO');
create type estado_puesto_nuevo as enum ('OPTIMO', 'BUENO', 'DEPLORABLE', 'FALTA TAPA');
alter table puestos alter column estado type estado_puesto_nuevo using estado::text::estado_puesto_nuevo;
alter table intervenciones alter column estado_nuevo type estado_puesto_nuevo using estado_nuevo::text::estado_puesto_nuevo;
drop type estado_puesto;
alter type estado_puesto_nuevo rename to estado_puesto;
alter table puestos add column tamano text check (length(tamano) <= 60);
comment on column puestos.tamano is 'Medidas del gabinete, texto libre (ej. 60 x 40 x 25 cm)';
create view puestos_mapa with (security_invoker = true) as
  select id, zona, direccion, estado, tamano, foto, creado_en,
    extensions.st_y(ubicacion::extensions.geometry) as lat,
    extensions.st_x(ubicacion::extensions.geometry) as lng,
    (select max(i.fecha) from intervenciones i where i.puesto_id = p.id) as ultima_intervencion
  from puestos p;
grant select on puestos_mapa to anon, authenticated;

-- ── Validaciones (testeo 16/12) ───────────────────────────
alter table puestos add constraint direccion_no_vacia check (btrim(direccion) <> '');

-- Al mover un puesto: misma regla que al darlo de alta (zona más cercana dentro de 1 km). El ID no cambia.
create or replace function zona_al_mover() returns trigger
language plpgsql set search_path = public, extensions as $$
begin
  select codigo into new.zona from zonas
  where extensions.st_dwithin(geom, new.ubicacion, 1000)
  order by extensions.st_distance(geom, new.ubicacion)
  limit 1;
  if new.zona is null then
    raise exception 'La ubicación está a más de 1 km de cualquier zona';
  end if;
  return new;
end $$;
create trigger puesto_mover before update of ubicacion on puestos
  for each row when (old.ubicacion is distinct from new.ubicacion) execute function zona_al_mover();

-- Intervenciones: no se aceptan fechas futuras (1 día de margen por la zona horaria).
create or replace function fecha_no_futura() returns trigger
language plpgsql set search_path = public as $$
begin
  if new.fecha > current_date + 1 then
    raise exception 'La fecha de la intervención no puede ser futura';
  end if;
  return new;
end $$;
create trigger intervencion_fecha before insert or update of fecha on intervenciones
  for each row execute function fecha_no_futura();

revoke execute on function zona_al_mover(), fecha_no_futura() from public, anon, authenticated;

-- ── Datos de la Planilla diaria del relevamiento (2027-01-01) ──
alter table public.puestos
  add column numero_planilla int unique check (numero_planilla > 0),
  add column fecha_relevamiento date,
  add column tipo_cable text check (btrim(tipo_cable) <> ''),
  add column puntos_luz int check (puntos_luz >= 0);
comment on column public.puestos.numero_planilla is 'N° de puesto en la Planilla diaria del relevamiento; único para no cargar dos veces el mismo';
create or replace view public.puestos_mapa with (security_invoker = true) as
  select id, zona, direccion, estado, tamano, foto, creado_en,
    extensions.st_y(ubicacion::extensions.geometry) as lat,
    extensions.st_x(ubicacion::extensions.geometry) as lng,
    (select max(i.fecha) from public.intervenciones i where i.puesto_id = p.id) as ultima_intervencion,
    numero_planilla, fecha_relevamiento, tipo_cable, puntos_luz
  from public.puestos p;
