# 4.1 DESPLIEGUE DE LA SOLUCIÓN FINAL

La versión final del sistema de gestión comercial e inventario de la Bodega Eben-Ezer se encuentra desplegada en la nube sobre servicios gestionados (PaaS). Respecto al MVP descrito en el punto 3.3.3, esta versión incorpora los módulos de Compras, Historial de ventas y compras, y el Asistente de Inteligencia Artificial, manteniendo la misma separación por capas y el flujo automatizado de integración y despliegue continuo.

## 4.1.1 ARQUITECTURA DE PRODUCCIÓN

La arquitectura de producción sigue el modelo cliente-servidor en capas. El usuario (administrador o cajero) accede desde el navegador a la aplicación web publicada en Vercel; esta consume la API REST del backend, que se ejecuta en un contenedor Docker en Render y persiste la información en PostgreSQL gestionado por Supabase. El asistente de IA se comunica únicamente desde el backend con los proveedores externos, de modo que ninguna clave de IA llega al navegador.

**Figura 6. Arquitectura de producción de la solución final**
`diagramas/despliegue-final/arquitectura-produccion.png`

La arquitectura se organiza en cuatro capas:

- **Capa de presentación (Vercel):** aplicación de página única (SPA) en React 19 y TypeScript, compilada con Vite 8 y publicada en la red de distribución de contenidos (CDN) de Vercel con HTTPS obligatorio. Una regla de reescritura (`vercel.json`) redirige todas las rutas a `index.html` para que React Router resuelva la navegación. La única variable configurada es `VITE_API_BASE_URL`, que contiene la URL pública de la API.
- **Capa de aplicación (Render):** API REST en Spring Boot 4.1 sobre Java 25, empaquetada en una imagen Docker de dos etapas (compilación con JDK y ejecución solo con JRE), que corre con un usuario sin privilegios de root. Atiende las rutas `/api/**`, valida el token JWT en cada petición, aplica el control de acceso por rol (ADMIN / CASHIER) y solo acepta peticiones del dominio de Vercel (CORS).
- **Capa de datos (Supabase):** PostgreSQL gestionado. La conexión se realiza mediante el *session pooler* de Supabase con cifrado SSL (`sslmode=require`). El backend usa como máximo 4 de las 15 conexiones disponibles por proyecto y se conecta con un usuario que solo tiene permisos CRUD.
- **Servicios externos de IA:** el asistente usa *tool calling* de solo lectura sobre los servicios del backend. OpenAI es el proveedor principal (modelo `gpt-4.1-mini`). Si no está configurado, se queda sin cuota o falla, el backend cambia automáticamente a OpenRouter como respaldo, con un tiempo máximo de espera por proveedor (`AI_TIMEOUT_SECONDS`).

## 4.1.2 COMPONENTES IMPLEMENTADOS

**Tabla 13. Componentes de la solución final en producción**

| Componente | Plataforma | Tecnología | Función |
|---|---|---|---|
| Frontend (SPA) | Vercel | React 19, TypeScript, Vite 8, HeroUI v3, Tailwind CSS v4, React Router | Interfaz web de ventas, inventario, compras, historial, administración y chat del asistente. Se publica en la CDN con HTTPS. |
| Backend (API REST) | Render | Java 25, Spring Boot 4.1, Spring Security, JWT (JJWT), Spring Data JPA / Hibernate, Docker | Lógica de negocio (ventas con FEFO, compras, inventario por kardex, consumo interno), autenticación y autorización. |
| Base de datos | Supabase | PostgreSQL | Persistencia de 20 tablas con integridad referencial, backups automáticos y cifrado en reposo. |
| Asistente IA | OpenAI / OpenRouter | API de chat con *tool calling* | Responde consultas sobre la tienda: stock bajo, productos por vencer, ventas del día y sugerencias de reposición. |
| Código fuente | GitHub | Git, ramas `feat/*`, Pull Requests | Control de versiones y revisión de cambios. |
| Integración continua | GitHub Actions | Workflows `ci-backend.yml` y `ci-frontend.yml` | Backend: compilación y pruebas con PostgreSQL temporal, y build de la imagen Docker. Frontend: lint y build. |

**Tabla 14. Variables de entorno de producción (actualización de la Tabla 12)**

| Plataforma | Variables | Propósito |
|---|---|---|
| Render | `DB_URL`, `DB_USERNAME`, `DB_PASSWORD`, `DB_POOL_MAX_SIZE`, `DB_POOL_MIN_IDLE` | Conexión SSL a Supabase con usuario solo CRUD y pool limitado. |
| Render | `JWT_SECRET`, `JWT_EXPIRATION_MS` | Firma HMAC-SHA256 y duración del token (24 h). |
| Render | `CORS_ALLOWED_ORIGINS` | Dominio de Vercel autorizado a llamar a la API. |
| Render | `ADMIN_NAME`, `ADMIN_USERNAME`, `ADMIN_PASSWORD` | Creación del administrador inicial. |
| Render | `OPENAI_API_KEY`, `OPENAI_MODEL` | Proveedor principal del asistente IA. |
| Render | `OPENROUTER_API_KEY`, `OPENROUTER_MODEL` | Proveedor de respaldo del asistente IA. |
| Render | `AI_TIMEOUT_SECONDS` | Tiempo máximo de espera por proveedor antes de pasar al siguiente. |
| Vercel | `VITE_API_BASE_URL` | URL pública de la API (no contiene secretos). |

## 4.1.3 EVIDENCIA DEL DESPLIEGUE FINAL

El despliegue de la versión final se realizó con el flujo de integración y despliegue continuo de la Figura 7. Cada cambio se desarrolla en una rama `feat/*` y se integra mediante Pull Request. GitHub Actions valida el backend (compilación, pruebas y build de la imagen Docker que usa Render) y el frontend (lint y build). Una vez aprobado e integrado en `main`, Render construye la imagen desde `backend/Dockerfile` y Vercel compila la SPA, ambos de forma automática. Render mantiene activa la versión anterior hasta que la nueva instancia arranca, así que no hay cortes de servicio. Finalmente, se verifica el servicio con `GET /api/health`.

**Figura 7. Flujo de despliegue continuo de la versión final**
`diagramas/despliegue-final/pipeline-despliegue.png`

**URLs de producción**

- Frontend: `<URL de Vercel>`
- API: `<URL de Render>/api`
- Repositorio: github.com/UtpProyectos/utp-ebenezer-store-management

**Capturas de evidencia (insertar a continuación)**

- **Figura 8.** Panel de Vercel con el último despliegue en estado *Ready* y su dominio de producción.
- **Figura 9.** Panel de Render con el servicio en estado *Live* y los logs de arranque de Spring Boot.
- **Figura 10.** Proyecto de Supabase con las tablas del esquema `public`.
- **Figura 11.** Ejecución exitosa de los workflows *Backend CI* y *Frontend CI* en GitHub Actions.
- **Figura 12.** Respuesta de `GET /api/health` en producción: `{"status":"UP"}`.
- **Figura 13.** Aplicación en producción: login, registro de una venta y consulta al asistente IA.

## 4.1.4 VALIDACIÓN DE LA VERSIÓN FINAL

Después del despliegue se ejecutaron pruebas funcionales sobre el entorno de producción para confirmar que todos los componentes están integrados y que se cumplen los controles de seguridad definidos en el punto 3.2.5.

**Tabla 15. Casos de validación de la versión final en producción**

| N.° | Caso de prueba | Resultado esperado | Resultado obtenido | Estado |
|---|---|---|---|---|
| 1 | Consultar `GET /api/health` | Respuesta 200 con `{"status":"UP"}` | | |
| 2 | Iniciar sesión como ADMIN | Acceso a todos los módulos, incluida la gestión de usuarios | | |
| 3 | Iniciar sesión como CASHIER | Acceso a ventas, compras y consumo; sin opciones de administración | | |
| 4 | Registrar una venta | Se descuenta el stock del lote que vence primero (FEFO) y la venta aparece en el historial | | |
| 5 | Registrar una compra con lote y fecha de vencimiento | Aumenta el stock y se crea el lote | | |
| 6 | Registrar un consumo interno | Salida de inventario registrada con el usuario responsable | | |
| 7 | Revisar alertas de stock bajo y de productos por vencer | Se listan los productos que corresponden | | |
| 8 | Preguntar al asistente IA "¿Cuánto vendí hoy?" | Respuesta basada en los datos reales de la tienda | | |
| 9 | Asistente con el proveedor principal no disponible | Responde mediante OpenRouter (respaldo) | | |
| 10 | Llamar a la API sin token | Respuesta 401 | | |
| 11 | Llamar a la API desde un origen no autorizado | El navegador bloquea la petición (CORS) | | |
| 12 | Recargar una ruta interna de la SPA (por ejemplo `/sales`) | La página carga sin error 404 | | |

Con estos resultados, la versión final se considera validada y lista para la operación diaria de la bodega.
