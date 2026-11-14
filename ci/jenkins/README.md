# Jenkins local · CI de El Ojo del Amo

Jenkins en Docker, en la laptop, para las actividades de DevOps. Lee el
repositorio privado con una llave de solo lectura, revisa la calidad, prueba
por módulos en paralelo, compila con la caché medida y avisa por Telegram (y a
GitHub, si tiene su token). **No despliega, no toca Supabase y no usa claves
reales**: el build lleva los mismos valores de relleno que
`.github/workflows/ci.yml`.

## Archivos

| Archivo                         | Qué hace                                                                       |
| ------------------------------- | ------------------------------------------------------------------------------ |
| `Jenkinsfile`                   | El pipeline (declarativo): etapas, parámetros y `post`; usa la librería ojo-ci |
| `libreria/vars/`                | Los pasos reutilizables de la librería compartida `ojo-ci`                     |
| `libreria/resources/ojo/`       | Sus scripts de Node: reporte, reporte JUnit por módulo, ESLint y avisos        |
| `Dockerfile` y `plugins.txt`    | La imagen: Jenkins LTS con Java 21, Node 22 y 10 plugins                       |
| `init.groovy.d/01-seguridad`    | Usuario `admin` (la clave del archivo del escritorio manda) y nada anónimo     |
| `init.groovy.d/02-credenciales` | La llave de GitHub, Telegram y GitHub (en `PENDIENTE` hasta pegarlas)          |
| `init.groovy.d/03-trabajo`      | Crea el trabajo `ojo-del-amo` desde el `Jenkinsfile` en cada arranque          |
| `init.groovy.d/04-libreria`     | Registra `libreria/` como librería global de confianza (`ojo-ci`)              |
| `levantar.ps1`                  | Levanta el contenedor en `127.0.0.1:8080` (no queda expuesto a la red)         |
| `ca/`                           | Raíces extra de la PC (por ejemplo, Avast revisa HTTPS); fuera de git          |

## La librería compartida `ojo-ci`

| Paso                  | Qué hace                                                                |
| --------------------- | ----------------------------------------------------------------------- |
| `ojoPaso`             | Corre un comando con nombre y tiempo; si falla, el aviso dice cuál fue  |
| `ojoCache`            | `npmCi` y `build`, con la caché de npm y de Next.js medidas             |
| `ojoCalidad`          | ESLint en JSON con un resumen legible (errores, advertencias y reglas)  |
| `ojoPruebasPorModulo` | Reparte las pruebas en 6 módulos y las corre en paralelo, una por etapa |
| `ojoReporte`          | Arma el «Reporte del pipeline» (módulos, caché, calidad y paralelismo)  |
| `ojoNotificar`        | Aviso por Telegram y marca del commit en GitHub                         |
| `ojoGithub`           | Marca el commit (`pending`, `success` o `failure`) si hay token         |
| `ojoTipoDeRama`       | `main`, `develop`, `feature` (también `fase/*`) u otra                  |
| `ojoCambios`          | ¿El último commit solo tocó documentación?                              |
| `ojoRecurso`          | Copia un script de `resources/` a la carpeta temporal del trabajo       |

## Levantarlo

1. Abrir Docker Desktop.
2. `docker build -t ojo-jenkins:lts ci/jenkins`
3. `powershell -ExecutionPolicy Bypass -File ci\jenkins\levantar.ps1`
   (`-Recrear` para un contenedor nuevo; el volumen `ojo-jenkins-home` guarda
   todo).
4. Entrar a `http://localhost:8080` con `admin` y la clave del archivo
   «Jenkins local - acceso (no compartir).txt» del escritorio.

La llave de GitHub vive fuera del proyecto
(`herramientas-claude\jenkins\secretos`). Su parte pública va en GitHub →
Settings → Deploy keys, **sin** permiso de escritura.

## Telegram y GitHub

1. En Telegram, `@BotFather` → `/newbot` → copiar el token y escribirle al
   bot.
2. Jenkins → Administrar Jenkins → Credentials → `telegram-bot-token` →
   Update → pegar el token en **Secret**. `telegram-chat-id` puede quedar en
   `PENDIENTE`: se usa el último chat que le escribió al bot.
3. Opcional, para marcar los commits: en GitHub, Settings → Developer settings
   → Fine-grained tokens → solo este repositorio y solo «Commit statuses: Read
   and write». Pegarlo en `github-status-token` (campo **Secret**).

## Las etapas

1. **Repositorio privado:** `git` con la credencial `github-deploy-key`.
2. **Dependencias:** `npm ci`, con la caché de npm medida.
3. **Calidad en paralelo:** tipos, ESLint (con resumen), Prettier y escaneo de
   secretos.
4. **Pruebas por módulo en paralelo:** pedidos, caja y facturación, inventario
   y finanzas, IA y marketing, idiomas y pantallas, y plataforma y seguridad.
   Cada una deja su reporte JUnit.
5. **Build:** `npm run build`, con la caché de Next.js medida (no en
   `feature/*` ni `fase/*`, ni si el último commit solo tocó documentación).
6. **Revisión completa, solo en `main`:** idiomas y código muerto, en
   paralelo.
7. **`post`:** `always` publica JUnit, el reporte y los artefactos; `success`
   y `failure` avisan; `cleanup` borra la prueba de demostración.

## Parámetros

- `RAMA`: la rama del repositorio (`main`, `develop`, `feature/*` o `fase/*`).
- `SIMULAR_FALLO`: agrega una prueba rota al módulo «pedidos», solo en el
  espacio de trabajo de Jenkins. Falla ese módulo y los demás siguen.
- `SIN_CACHE`: instala y compila en frío, para comparar con la caché.

## Optimizaciones (actividad grupal)

- **Paralelismo:** 4 revisiones de calidad y 6 módulos de pruebas, cada grupo a
  la vez.
- **Caché:** npm reutiliza los paquetes (`npm ci` sigue siendo exacto al
  `package-lock.json`) y el espacio de trabajo conserva `.next/cache`. Cada
  corrida mide los paquetes que salieron de la caché, las descargas y los
  tiempos.
- **Ejecución selectiva:** el parámetro `RAMA` decide las etapas, y un cambio
  de solo documentación se salta el build.
- **Modularidad:** la librería compartida `ojo-ci`, y cada comando es un script
  de `package.json`: el mismo de GitHub Actions y de Husky.
