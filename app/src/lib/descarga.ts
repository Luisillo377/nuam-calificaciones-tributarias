/**
 * HU-12 · Descarga un archivo generado en el navegador (D30 F-4): sin red ni Storage.
 * El enlace temporal se quita y la URL se libera en el mismo momento.
 */
export function descargarArchivo(contenido: Blob, nombre: string): void {
  const url = URL.createObjectURL(contenido)
  const a = document.createElement('a')
  a.href = url
  a.download = nombre
  a.rel = 'noopener'
  document.body.append(a)
  a.click()
  a.remove()
  // Se libera después del clic: algunos navegadores leen la URL en la tarea siguiente
  setTimeout(() => URL.revokeObjectURL(url), 0)
}
