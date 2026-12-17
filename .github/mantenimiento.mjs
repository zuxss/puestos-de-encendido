// Descarga las fotos y revisa la consistencia entre puestos y fotos.
// Escribe mantenimiento/estado.md (solo cantidades, el repositorio es público).
import { createClient } from '@supabase/supabase-js';
import { mkdirSync, writeFileSync, readFileSync } from 'node:fs';

const sb = createClient(process.env.SUPABASE_URL, process.env.SUPABASE_KEY);
const problemas = [];

const { data: puestos, error: e1 } = await sb.from('puestos_mapa').select('id,foto,estado');
if (e1) throw e1;
const { count: nInterv, error: e2 } = await sb.from('intervenciones').select('*', { count: 'exact', head: true });
if (e2) throw e2;

const archivos = [];
for (let desde = 0; ; desde += 1000) {
  const { data, error } = await sb.storage.from('fotos').list('', { limit: 1000, offset: desde });
  if (error) throw error;
  archivos.push(...data.filter(a => a.id)); // sin carpetas
  if (data.length < 1000) break;
}

mkdirSync('salida/fotos', { recursive: true }); mkdirSync('mantenimiento', { recursive: true });
let bytes = 0, fallidas = 0;
for (const a of archivos) {
  const { data, error } = await sb.storage.from('fotos').download(a.name);
  if (error) { fallidas++; continue; }
  const buf = Buffer.from(await data.arrayBuffer());
  bytes += buf.length;
  writeFileSync(`salida/fotos/${a.name}`, buf);
}

const nombres = new Set(archivos.map(a => a.name));
const conFoto = new Set(puestos.filter(p => p.foto).map(p => p.foto));
const sinArchivo = puestos.filter(p => p.foto && !nombres.has(p.foto)).map(p => p.id);
const huerfanas = archivos.filter(a => !conFoto.has(a.name)).length;
const sinFoto = puestos.filter(p => !p.foto).length;
const sinEstado = puestos.filter(p => !p.estado).length;
const mb = bytes / 1048576;
const mbBase = Number(readFileSync('salida/tamano_base.txt', 'utf8').trim()) / 1048576;

if (fallidas) problemas.push(`${fallidas} fotos no se pudieron descargar`);
if (sinArchivo.length) problemas.push(`${sinArchivo.length} puestos apuntan a una foto que no existe: ${sinArchivo.join(', ')}`);
if (mb > 800) problemas.push(`Las fotos ocupan ${mb.toFixed(0)} MB de 1024 MB del plan gratuito`);
if (mbBase > 400) problemas.push(`La base ocupa ${mbBase.toFixed(0)} MB de 500 MB del plan gratuito`);

const fecha = new Date().toLocaleString('es-AR', { timeZone: 'America/Argentina/Buenos_Aires', hour12: false });
writeFileSync('mantenimiento/estado.md', `# Informe de mantenimiento

Último chequeo: ${fecha}

| Dato | Valor |
| --- | --- |
| Puestos | ${puestos.length} |
| Intervenciones | ${nInterv} |
| Puestos sin foto | ${sinFoto} |
| Puestos sin estado | ${sinEstado} |
| Fotos guardadas | ${archivos.length} (${mb.toFixed(1)} MB de 1024 MB) |
| Fotos sin puesto (sobrantes) | ${huerfanas} |
| Tamaño de la base | ${mbBase.toFixed(1)} MB de 500 MB |

${problemas.length ? problemas.map(p => `- ⚠️ ${p}`).join('\n') : '- ✅ Sin problemas'}
`);
console.log(readFileSync('mantenimiento/estado.md', 'utf8'));
