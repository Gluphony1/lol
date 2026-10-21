# Plan de implementación: Luma modular, fluida y offline

## Objetivo

Convertir los monolitos actuales de web y Flutter en módulos entendibles, unificar el producto visualmente y permitir escuchar favoritos y playlists descargadas sin conexión.

## Decisiones

- Arquitectura: modular por funcionalidad con capas ligeras.
- Diseño: reproductor editorial oscuro, inspirado en los patrones de uso de YouTube Music y adaptado a la identidad lima de Luma.
- Offline: Cache Storage en web; almacenamiento privado de la aplicación en Android.

## Fase 1: Fundaciones

- [x] Documentar la arquitectura y las fronteras.
- [x] Extraer modelos, datos iniciales, utilidades y cliente de API de la web.
- [x] Extraer tema, modelos, cliente de API y almacenamiento de Flutter.

**Verificación:** TypeScript, lint y análisis de Dart siguen funcionando.

## Fase 2: Biblioteca offline

- [x] Crear el índice web de descargas y cachear audio bajo solicitud explícita.
- [x] Mostrar descargas y estado de conexión en la biblioteca web.
- [x] Persistir playlists, favoritos y descargas Android.
- [x] Reproducir archivos locales antes de intentar red en Android.

**Verificación:** poner el dispositivo/navegador sin red y reproducir un favorito o playlist descargado.

## Fase 3: Experiencia compartida

- [x] Reorganizar home, biblioteca y now-playing alrededor de acciones claras.
- [x] Aplicar tokens compartidos de color, superficie, espaciado y movimiento.
- [x] Añadir transiciones breves, interrumpibles y respetuosas de reducción de movimiento.

**Verificación:** recorrido manual de descubrir → reproducir → guardar → descargar → modo avión.

## Riesgos

| Riesgo | Mitigación |
|---|---|
| Las respuestas de streaming pueden ser pesadas | Descargas explícitas, cola secuencial y límite visible. |
| Cache Storage puede limpiarse | Comprobar cada reproducción y mostrar estado descargado real. |
| Refactor grande rompe la reproducción | Extraer primero código sin efectos, construir y probar después de cada módulo. |
| Diferencias entre web y Android | Compartir contratos y nombres de estados, no una implementación forzada. |
