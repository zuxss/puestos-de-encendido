# Puestos de Encendido — Tucumán

Registro interno de puestos de encendido de alumbrado público (Supabase + mapa).

- `index.html`: la app (mapa, listado y carga). Publicada con GitHub Pages; requiere usuario de Supabase.
- `sql/schema.sql`: esquema de la base. `sql/pruebas.sql`: pruebas del esquema.
- `zonas/`: KML original de My Maps, script que lo corrige y polígonos resultantes.

## Backup y mantenimiento

- `.github/workflows/backup.yml`: todos los domingos a las 03:00 (Argentina) copia la base (esquema `public`) y las fotos, las cifra con una contraseña y las guarda 90 días como archivo del workflow (Actions > Backup semanal > el run > Artifacts). También revisa la consistencia entre puestos y fotos y escribe `mantenimiento/estado.md`. Si encuentra un problema, el run falla y GitHub avisa por mail.
- `.github/workflows/mantener-activa.yml`: una consulta cada 3 días para que Supabase no pause el proyecto.
- Secretos necesarios (Settings > Secrets and variables > Actions): `SUPABASE_DB_URL` (cadena de conexión "Session pooler" de Supabase, con la contraseña de la base) y `BACKUP_PASSPHRASE` (la contraseña para cifrar los backups; guardala en un lugar seguro, sin ella no se pueden abrir).

### Restaurar

1. Descargar el archivo `backup-AAAA-MM-DD.tar.gz.gpg` del run.
2. Descifrar: `gpg -d backup-AAAA-MM-DD.tar.gz.gpg > backup.tar.gz` y `tar -xzf backup.tar.gz` (queda `base.dump` y la carpeta `fotos/`).
3. Base: en un proyecto con PostGIS instalado en el esquema `extensions`, `pg_restore --no-owner --clean --if-exists -d "<cadena de conexión>" base.dump`. Los usuarios de acceso no se incluyen: se vuelven a crear en Authentication.
4. Fotos: subirlas al bucket `fotos` con el mismo nombre (`ID.jpg`).
