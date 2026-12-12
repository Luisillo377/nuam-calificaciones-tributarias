"""Prepara un respaldo de scripts/respaldo.ps1 para restaurarlo (T20, NUAM-16).

Uso, desde la raíz del repositorio:
    python -I scripts/restauracion_preparar.py respaldos/<fecha-hora>

Escribe dos archivos en esa misma carpeta, que git ignora:

- datos_restaurable.sql: copia de datos.sql sin los bloques COPY vacíos. El
  dump trae tablas que administra Supabase (por ejemplo, storage.buckets_vectors)
  que el rol postgres de un proyecto nuevo no puede escribir. Si esas tablas
  vienen vacías no hay nada que perder, y su COPY de 0 filas haría fallar la
  restauración entera. Si alguna trae filas, el COPY se conserva y psql lo
  reporta: no se esconde ningún dato.
- storage_politicas.sql: las políticas de storage.objects definidas en
  supabase/migrations. `supabase db dump` no incluye el esquema storage, así
  que esas políticas no vienen en esquema.sql.

El respaldo original (datos.sql) no se modifica.
"""
import re
import sys
from pathlib import Path

RAIZ = Path(__file__).resolve().parent.parent


def filtrar_copy_vacios(origen: Path, destino: Path) -> list[str]:
    omitidos: list[str] = []
    with origen.open(encoding='utf-8', newline='') as f, destino.open('w', encoding='utf-8', newline='') as o:
        cabecera = None
        bloque: list[str] = []
        for linea in f:
            if cabecera is None:
                if linea.startswith('COPY '):
                    cabecera, bloque = linea, []
                else:
                    o.write(linea)
            elif linea.rstrip('\r\n') == '\\.':
                if bloque:
                    o.write(cabecera)
                    o.writelines(bloque)
                    o.write(linea)
                else:
                    omitidos.append(cabecera.split(' ')[1])
                cabecera = None
            else:
                bloque.append(linea)
    return omitidos


def politicas_storage(destino: Path) -> int:
    patron = re.compile(r'CREATE POLICY\s+\w+\s+ON\s+storage\.objects\b.*?;', re.S | re.I)
    sentencias = []
    for migracion in sorted((RAIZ / 'supabase' / 'migrations').glob('*.sql')):
        for m in patron.finditer(migracion.read_text(encoding='utf-8')):
            sentencias.append(f'-- {migracion.name}\n{m.group(0)}\n')
    destino.write_text('\n'.join(sentencias), encoding='utf-8')
    return len(sentencias)


def main() -> None:
    if len(sys.argv) != 2:
        sys.exit('Uso: python -I scripts/restauracion_preparar.py respaldos/<fecha-hora>')
    carpeta = Path(sys.argv[1])
    omitidos = filtrar_copy_vacios(carpeta / 'datos.sql', carpeta / 'datos_restaurable.sql')
    print(f'datos_restaurable.sql: {len(omitidos)} bloques COPY vacíos omitidos')
    for tabla in omitidos:
        print(f'  - {tabla}')
    n = politicas_storage(carpeta / 'storage_politicas.sql')
    print(f'storage_politicas.sql: {n} políticas de storage.objects')


if __name__ == '__main__':
    main()
