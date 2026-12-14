# Mapa de diagnóstico y resolución: `Stream unavailable`

## Propósito

Identificar por qué una reproducción online falla antes de cambiar el hosting. Este documento es un mapa de investigación y decisiones; no modifica la implementación ni autoriza un despliegue.

## Recorrido actual confirmado en el código

```mermaid
flowchart LR
  B[Reproductor del navegador] -->|GET /api/luma/refresh| W[Web / Cloudflare Worker]
  B -->|GET /api/luma/stream?id=...| W
  W -->|LUMA_BACKEND_ORIGIN| A[Backend Python]
  A --> R[Resolver de la fuente de audio]
  R --> U[Fuente upstream]
  U -->|bytes de audio en fragmentos| A
  A -->|respuesta HTTP en streaming| W
  W -->|respuesta HTTP en streaming| B
  A -. perfiles / biblioteca / metadatos .-> D[(PostgreSQL o Neon)]
```

- El cliente construye la URL `/api/luma/stream` en `features/music/data/luma-api.ts`.
- `app/api/luma/[...path]/route.ts` reenvía la solicitud al backend y devuelve su cuerpo como respuesta en streaming.
- `local-backend/server.py` resuelve el audio upstream y lo copia al cliente en fragmentos de 32 KB. No almacena la canción completa antes de enviarla.
- En Compose, web, backend y Postgres son servicios separados. En el intento de despliegue citado, Cloudflare alojaba la web, Render el backend y Neon la base de datos. Neon no transporta los bytes de audio.
- El código de configuración usa `LUMA_BACKEND_ORIGIN` en entornos alojados; si no existe, la función cae a `http://127.0.0.1:8765`. Ese loopback dentro de un Worker no apunta a Render.

Referencias de código: [`luma-api.ts`](../features/music/data/luma-api.ts), [`route.ts`](../app/api/luma/%5B...path%5D/route.ts), [`request-identity.ts`](../app/api/_lib/request-identity.ts), [`server.py`](../local-backend/server.py), [`compose.yaml`](../compose.yaml).

## Diagnóstico por evidencia

### 1. Configuración y disponibilidad

1. En el entorno del Worker, comprobar que `LUMA_BACKEND_ORIGIN` contiene la URL HTTPS base del backend alojado, sin ruta `/api`.
2. Comprobar que `LUMA_BACKEND_PROXY_SECRET` está configurado en ambos lados y coincide. No incluirlo en capturas, logs ni tickets.
3. Consultar `/api/luma/health` desde el dominio público de la web y confirmar que llega al backend. Revisar también `/health` directamente en el servicio de backend.
4. Confirmar que el servicio no está dormido, reiniciando o inaccesible desde el Worker.

### 2. Una reproducción controlada

Elegir una canción que falle y guardar solo estos datos: hora, ID del video, resultado HTTP de `/refresh`, resultado HTTP de `/stream`, duración hasta el primer byte y bytes enviados. En DevTools → Network, sumar todas las solicitudes `stream`, incluidas respuestas `206` por rangos. Correlacionar la hora e ID con Render.

El backend ya registra etapas como `source_resolution`, `upstream_response` y `first_audio_chunk`. También incrementa `bytes_sent`; el camino exitoso de reproducción normal no emite actualmente un resumen final de esos bytes, por lo que un futuro cambio de diagnóstico debería añadir un registro agregado sin correo, tokens ni otros identificadores personales.

### 3. Árbol de decisión

| Evidencia | Capa probable | Acción siguiente |
|---|---|---|
| `/api/luma/health` no llega al backend o devuelve 503 | Variables, DNS, ruta o servicio apagado | Corregir origen/secreto/red; no tocar el resolvedor todavía |
| `/refresh` falla antes de abrir la fuente | Backend/resolvedor | Leer código HTTP y etapa exacta en el log; conservar una reproducción de referencia |
| Respuesta indica verificación, restricción o rate limit de la fuente | Fuente/proveedor | No intentar evadir la protección ni rotar identidades; pasar a una vía de reproducción autorizada |
| URL resuelta, pero upstream devuelve 403/410 | URL firmada vencida, permisos o fuente | Comprobar una única renovación inmediata y que el cliente use la URL nueva |
| `/stream` empieza con 200/206 y luego se trunca | Transporte, rangos, timeout o desconexión | Comparar bytes esperados/recibidos y probar con una conexión estable y concurrencia baja |
| Backend registra primer fragmento, pero el navegador no lo recibe | Proxy Worker/red de salida | Correlacionar duración y tamaño a través de cada salto; probar la respuesta Range de extremo a extremo |
| Solo falla en Render, con el mismo ID funcionando localmente | Diferencia del entorno de salida | Confirmar si el upstream rechaza/limita el tráfico del entorno alojado; cambiar de host no se considera arreglo hasta probar la causa |

Una prueba de salud verde verifica disponibilidad del servicio, no que el proveedor entregue audio.

## Rutas de solución

### A. Si falla la conexión Worker → backend

Configurar los orígenes y secretos por entorno, confirmar los endpoints de salud y repetir la canción de control. Esta rama puede resolverse sin cambiar de proveedor ni el flujo del reproductor.

### B. Si falla la fuente de audio

El diseño actual obtiene audio de videos y lo retransmite desde un servicio propio. Los términos de YouTube limitan el acceso automatizado, la descarga y la evasión de medidas de protección; YouTube Data API ofrece datos de videos/listas, no un endpoint general para reproducir audio en un reproductor propio. Para un producto con pagos, la solución sostenible es usar el reproductor oficial con sus restricciones, un proveedor que conceda derechos de streaming para el uso previsto, o audio que Luma/creadores tengan derecho a distribuir. Cambiar Render por otro host no elimina esta dependencia.

### C. Si el audio sí está autorizado pero la retransmisión es el cuello de botella

Evitar que cada reproducción salga por el backend de Luma. Para catálogo propio o autorizado, servir el archivo desde almacenamiento/CDN con soporte de rangos; el backend conserva autenticación, biblioteca y permisos. Cloudflare R2 tiene una cuota mensual gratuita publicada de 10 GB-mes y transferencia saliente sin cargo, con cobro potencial por almacenamiento/operaciones sobre el límite. No usar este camino para copiar música de terceros sin autorización.

### D. Si el límite es presupuesto

No desplegar el mismo proxy de audio en otro proveedor esperando que sea gratis. Medir primero el egress por canción y por hora, proyectar el uso mensual y evaluar límites duros/cargos antes de activar facturación. La web pública, indexación y webhooks de pago se pueden separar del transporte de audio, pero eso por sí solo no arregla la reproducción.

## Medición económica

Estimación aproximada, antes de overhead: `GB/mes ≈ oyentes × horas por oyente al día × días × bitrate_kbps × 0.00045`.

Ejemplo a 128 kbps: 1 oyente × 1 hora diaria × 30 días ≈ 1.73 GB/mes; 10 oyentes con el mismo patrón ≈ 17.3 GB/mes. Sustituir 128 kbps por el bitrate medido y contrastarlo con las métricas del proveedor. Los seeks y reintentos pueden añadir solicitudes/bytes.

## Indexación y pagos: chequeos aparte

- `app/robots.ts` construye el sitemap con `LUMA_PUBLIC_ORIGIN`; Compose lo establece a `http://localhost:8787` por defecto.
- `app/sitemap.ts` usa `NEXT_PUBLIC_SITE_URL` y, si falta, `https://luma.tail7625a9.ts.net`.
- En el entorno público, ambos deben anunciar el mismo origen canónico real. Si no se sobrescribe la configuración de Compose, el `robots.txt` podría anunciar un sitemap local.
- La página debe ser pública y accesible para Googlebot. Un sitemap ayuda a descubrir URLs, pero no garantiza que Google las indexe.
- Para pagos, el proveedor puede alojar el checkout; Luma necesita un webhook público, estable y validado para conceder o retirar beneficios. Esto puede alojarse aparte del flujo de audio, pero no debería depender de la PC encendida.

Referencias: [`robots.ts`](../app/robots.ts), [`sitemap.ts`](../app/sitemap.ts).

## Criterio para dar el problema por resuelto

- El dominio público llega al backend sin depender de la computadora personal.
- La canción de control se reproduce repetidamente con respuestas HTTP y rangos correctos; se conoce tiempo al primer fragmento y bytes transferidos.
- Las respuestas de error identifican si el fallo es interno o del proveedor, sin presentar todos los casos como `Stream unavailable`.
- Se ha verificado el límite de concurrencia y el costo estimado de transferencia antes de abrir el uso a más oyentes.
- El audio y el modelo de distribución elegido son compatibles con los permisos de la fuente.
- El sitio anuncia su mismo dominio canónico en `robots.txt` y `sitemap.xml`; el webhook de pagos responde de forma independiente al PC.
