-- Prueba local del esquema. Falla con error si algo no se cumple.
do $$
declare e text;
begin
  -- la zona sale de la ubicación
  insert into puestos (direccion, ubicacion, estado)
  values ('Calle 1', 'POINT(-65.20 -26.80)',  'FALTA TAPA'),  -- Norte
         ('Calle 2', 'POINT(-65.245 -26.795)', 'BUENO'),      -- área de las avenidas -> Norte
         ('Calle 3', 'POINT(-65.21 -26.86)',  'OPTIMO'),      -- Este
         ('Calle 4', 'POINT(-65.25 -26.845)', 'OPTIMO'),      -- Oeste
         ('Calle 5', 'POINT(-65.207 -26.83)', 'OPTIMO'),      -- Centro
         ('Calle 6', 'POINT(-65.1953 -26.8257)', 'OPTIMO'),   -- era hueco
         ('Calle 7', 'POINT(-65.159 -26.812)',  'OPTIMO');      -- fuera de todo, a menos de 1 km -> Norte
  assert (select array_agg(id order by direccion) from puestos)
       = '{N-001,N-002,E-001,O-001,CE-001,N-003,N-004}', 'IDs por zona: ' || (select array_agg(id order by direccion) from puestos)::text;

  -- lejos de todas las zonas: rechazado
  begin
    insert into puestos (direccion, ubicacion, estado) values ('X', 'POINT(-65.0 -26.8)', 'OPTIMO');
    raise exception 'debió fallar';
  exception when others then e := sqlerrm; end;
  assert e like 'La ubicación%', 'lejos: ' || e;

  -- intervención que cambia el estado
  insert into intervenciones (puesto_id, fecha, operario, tipo, detalle, estado_nuevo)
  values ('N-001', '2026-11-20', 'C3', 'Colocación de tapa', 'tapa nueva', 'OPTIMO');
  assert (select estado from puestos where id = 'N-001') = 'OPTIMO', 'cambia estado';

  -- intervención sin estado no cambia nada
  insert into intervenciones (puesto_id, fecha, operario, tipo)
  values ('N-001', '2026-11-21', 'C7', 'Limpieza');
  assert (select estado from puestos where id = 'N-001') = 'OPTIMO', 'sin estado no cambia';

  -- carga tardía con fecha anterior no pisa el estado más reciente
  insert into intervenciones (puesto_id, fecha, operario, tipo, estado_nuevo)
  values ('N-001', '2026-11-01', 'C1', 'Ajuste de llaves', 'DEPLORABLE');
  assert (select estado from puestos where id = 'N-001') = 'OPTIMO', 'fecha vieja no pisa';

  -- ID fijo
  begin
    update puestos set id = 'N-999' where id = 'CE-001';
    raise exception 'debió fallar';
  exception when others then e := sqlerrm; end;
  assert e like 'El ID%', 'id fijo: ' || e;

  -- operario inexistente rechazado
  begin
    insert into intervenciones (puesto_id, fecha, operario, tipo) values ('N-001', now(), 'C99', 'Limpieza');
    raise exception 'debió fallar';
  exception when foreign_key_violation then null; end;

  -- operario OTROS aceptado
  insert into intervenciones (puesto_id, fecha, operario, tipo, detalle) values ('N-001', now(), 'OTROS', 'Limpieza', 'Pérez (externo)');
  assert (select nombre from operarios where codigo = 'C1') = 'PEÑALVA', 'nombres';

  -- inspección: cambia el estado sin trabajo
  insert into intervenciones (puesto_id, fecha, operario, tipo, estado_nuevo) values ('N-001', '2026-12-31', 'C2', 'Inspección', 'DEPLORABLE');
  assert (select estado from puestos where id = 'N-001') = 'DEPLORABLE', 'inspección';

  raise notice 'TODO OK';
end $$;
