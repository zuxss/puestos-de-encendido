# Arma las 4 zonas sin superposiciones ni huecos a partir del KML.
import sys, json, xml.etree.ElementTree as ET
from shapely.geometry import Polygon, LineString, MultiPoint, mapping
from shapely.ops import unary_union, transform
from shapely import voronoi_polygons, segmentize, make_valid
import pyproj
K = '{http://www.opengis.net/kml/2.2}'
fwd = pyproj.Transformer.from_crs(4326, 32720, always_xy=True).transform
back = pyproj.Transformer.from_crs(32720, 4326, always_xy=True).transform
coords = lambda g: [tuple(map(float, x.split(',')[:2])) for x in next(g.iter(K+'coordinates')).text.split()]

root = ET.parse(sys.argv[1]).getroot()
raw, lines = {}, {}
for p in root.iter(K+'Placemark'):
    n = p.findtext(K+'name')
    for g in p.iter(K+'Polygon'):
        c = coords(g)
        if len(c) < 6: continue                       # triángulo "Norte" de 23 m2: error de dibujo
        raw[n] = transform(fwd, Polygon(c))
    for g in p.iter(K+'LineString'):
        lines[n] = coords(g)

Z = {'N': raw['Norte'], 'O': raw['OESTE'], 'E': raw['Zona Sur Este'], 'CE': raw['Centro - 4 Avenidas']}
# Área encerrada por Camino del Perú + Aguirre -> Norte. Se cierra por dentro de Norte.
cdp, agu = lines['Av. Camino del Peru'], lines['Av. Francisco de Aguirre']
pocket = transform(fwd, Polygon(cdp + agu[1:] + [(agu[-1][0], -26.814), (cdp[0][0], -26.814)]))
pocket = pocket.difference(unary_union([Z[k] for k in ('O', 'E', 'CE')]))
Z['N'] = Z['N'].union(pocket)

# Cobertura total: unión con huecos y franjas finas (<40 m) rellenas.
U = unary_union(list(Z.values()))
C = U.buffer(40, join_style='mitre').buffer(-40, join_style='mitre').union(U)
C = Polygon(C.exterior) if C.geom_type == 'Polygon' else unary_union([Polygon(g.exterior) for g in C.geoms])

# Parte exclusiva de cada zona; lo disputado (superposiciones y huecos) va a la más cercana,
# o sea, se corta por la mitad.
excl = {k: g.difference(unary_union([o for j, o in Z.items() if j != k])) for k, g in Z.items()}
pts, owner, seen = [], [], set()
for k, g in excl.items():
    for part in getattr(g, 'geoms', [g]):
        for x, y in segmentize(part.exterior, 5).coords:
            key = (round(x, 2), round(y, 2))
            if key in seen: continue                  # vértices compartidos entre zonas
            seen.add(key); pts.append((x, y)); owner.append(k)
cells = voronoi_polygons(MultiPoint(pts), extend_to=C, ordered=True)
near = {k: [] for k in Z}
for cell, k in zip(cells.geoms, owner): near[k].append(cell)
rest = C.difference(unary_union(list(excl.values())))
final = {k: make_valid(excl[k].union(unary_union(near[k]).intersection(rest)).buffer(0)) for k in Z}

# Descarta migajas (<100 m2) que deja el corte; la base las cubre con "zona más cercana".
final = {k: unary_union([p for p in getattr(g, 'geoms', [g]) if p.geom_type == 'Polygon' and p.area > 100]) for k, g in final.items()}
# Chequeos
tot = sum(g.area for g in final.values())
U2 = unary_union(list(final.values()))
for a in final:
    for b in final:
        if a < b: assert final[a].intersection(final[b]).area < 1, (a, b)
assert abs(U2.area - C.area) < 100 and abs(tot - C.area) < 100, (tot, C.area)
for k, g in final.items(): print(k, '%.2f km2' % (g.area / 1e6), g.geom_type)

NOMBRES = {'N': 'Norte', 'O': 'Oeste', 'E': 'Este', 'CE': 'Centro'}
out = {k: transform(back, g.simplify(1).buffer(0.01, join_style='mitre').buffer(-0.01, join_style='mitre')) for k, g in final.items()}  # limpia púas de ancho cero
assert all(g.is_valid and g.geom_type == 'Polygon' for g in out.values())
json.dump({'type': 'FeatureCollection', 'features': [
    {'type': 'Feature', 'properties': {'codigo': k, 'nombre': NOMBRES[k]}, 'geometry': mapping(g)} for k, g in out.items()]},
    open(sys.argv[2] + '.geojson', 'w'))
with open(sys.argv[2] + '.sql', 'w') as f:
    f.write('-- Polígonos de zonas (generado desde el KML)\n')
    for k, g in out.items():
        f.write(f"insert into zonas (codigo, nombre, geom) values ('{k}', '{NOMBRES[k]}', "
                f"extensions.st_multi(extensions.st_geomfromtext('{g.wkt}', 4326))::extensions.geography);\n")
