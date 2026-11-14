# 35 · Graphify: el grafo del código para consultar la arquitectura

**Qué es.** [Graphify](https://github.com/Graphify-Labs/graphify) lee el código
con tree-sitter y arma un grafo: qué archivo importa a cuál, qué función llama
a cuál y qué funciones SQL define cada migración. Sirve para orientarse antes
de un cambio que cruza módulos («¿qué se rompe si toco esto?»).

**Qué no es.**
- No es parte del producto: es una herramienta de desarrollo, como ESLint.
- No reemplaza leer el código: **el código fuente manda**. El grafo puede
  estar desactualizado o tener relaciones inferidas.

Se instaló el 2026-10-12, a pedido del dueño. Usamos un prompt que él trajo
(con ChatGPT), con los ajustes de abajo.

## 1. Cómo está instalado

- **`uv` 0.12.20** con `python -m pip install "uv==0.12.20"`, del 28/09/2026.
- **`graphifyy[sql]` 0.9.71** con `uv tool install "graphifyy[sql]==0.9.71"
  --with "tree-sitter-sql==0.3.11"`.
  - Es una herramienta aislada del usuario: el ejecutable está en
    `~/.local/bin/graphify` y sus dependencias en `%APPDATA%\uv\tools`.
  - No toca `package.json` ni `node_modules`.
  - El paquete se llama `graphifyy`, con dos «y»; el README oficial avisa
    que los otros `graphify*` no son suyos.
- **Versiones fijas y de al menos dos semanas:**
  - Graphify publica casi a diario. Si una versión saliera comprometida,
    suele notarse en días.
  - Para subir de versión se elige una con dos semanas de vida y se cambia
    este documento.
- **Lo que NO se instaló, a propósito:**
  - **`graphify install`:** escribe en `~/.claude/CLAUDE.md`, la configuración
    **global**, que afecta a todos los proyectos del usuario.
  - **`graphify claude install`:** agrega hooks `PreToolUse` en cada uso de
    Bash, Grep, Read y Glob. Inyectan «MANDATORY: run graphify first» y
    lanzan Python en cada llamada. Va contra esta regla: el grafo se consulta
    cuando sirve, el código manda.
  - **`graphify hook install`:** hooks de git que rehacen el grafo en cada
    commit.
  - **El servidor MCP:** no hace falta, el CLI alcanza.

## 2. Cómo se usa desde Claude Code

Consultas puntuales, sin cargar `graph.json` entero:

| Para qué | Comando |
| --- | --- |
| Qué es un nodo y con qué se conecta | `graphify explain "OrderCard"` |
| Qué se ve afectado si cambio algo | `graphify affected "paymentStatusOf" --depth 2` |
| Cómo se conectan dos piezas | `graphify path "OrdenesPage" "loadBrowserClient"` |
| Una pregunta abierta, con tope | `graphify query "cómo se crea un pedido" --budget 1500` |
| Los nodos más conectados | `graphify god-nodes --top 10` |

- Si un nombre es ambiguo, el comando lista las opciones con su archivo.
  Por ejemplo, `create_order` aparece una vez por cada migración que la
  redefinió; la vigente es la de la migración más nueva.
- La vista para personas es `graphify-out/graph.html`, que se abre en el
  navegador.

**Límites conocidos:**
- No une las llamadas `.rpc("x")` de TypeScript con la función SQL `x`.
  Para eso: `grep -rn '"x"' lib/services`.
- Las relaciones `INFERRED` son suposiciones; las `EXTRACTED` salen del
  código.

## 3. Cuándo se rehace

Solo después de cambios de **estructura**: archivos o módulos nuevos,
renombres, migraciones nuevas. No por cada cambio chico.

```bash
graphify extract . --code-only --max-workers 2   # incremental: solo lo que cambió
graphify cluster-only . --no-label               # informe y graph.html, sin IA
```

- **`--code-only`:** solo código, con tree-sitter local. Ningún archivo sale
  de la máquina y no hace falta clave de IA.
- **`--no-label`:** los grupos no se nombran con IA.
- **`--max-workers 2`:** limita la memoria. Esta máquina ya se quedó sin
  memoria una vez.
- La primera vez tardó 19 segundos.
- Si en el entorno hay una clave de IA (Gemini, OpenAI…), estos dos flags
  evitan igual que se use.

## 4. Qué queda fuera del grafo

- **Todo lo de `.gitignore`:** `.env*`, `*.p12`, `*.pem`, `node_modules`,
  `.next`, salidas de pruebas.
- **`.graphifyignore`:**
  - secretos y respaldos (repetidos por si acaso): `.env*`, `*.p12`, `*.pfx`,
    `*.pem`, `*.key`, `*.dump`, `*.backup`, `*.sql.gz`, `respaldo*/`,
    `backups/`;
  - datos y generados: `lib/database.types.ts`, `messages/`, `public/`,
    `supabase/seed.sql`, `supabase/data/`, los XSD del SRI;
  - documentos: `docs/`, `ai/`, `*.md`, `*.docx`, `*.pdf`.
- **La base de datos nunca:** el grafo lee las migraciones (el esquema), no
  los datos. No se usa `--postgres`.
- **La salida `graphify-out/` no se sube** (está en `.gitignore`).

**Verificado el 2026-10-12** con un script que revisa la salida:
- 532 archivos en el grafo, ninguno fuera de lo permitido;
- cero coincidencias de JWT, claves `sk-ant-` o `re_`, llaves privadas,
  valores de la clave secreta de Supabase, correos de Gmail y RUC.

**Rehecho el 2026-10-21** (8.2), incremental: 8 781 nodos, 23 986
relaciones y 361 grupos, de 1 203 archivos. La misma revisión de la salida:
cero JWT, claves `sk-ant-` o `re_`, llaves privadas, correos de Gmail y RUC.

## 5. Problemas comunes

| Síntoma | Qué hacer |
| --- | --- |
| `tree_sitter_sql not installed` y las `.sql` no aportan nada | Reinstalar con el extra `[sql]` (comando de §1) |
| El grafo no muestra algo nuevo | Rehacerlo (§3) |
| `Ambiguous: 'x' matches N nodes` | Usar el id que lista el comando, o un nombre más específico |
| Se queda sin memoria | `--max-workers 1`, y cerrar la pila local de Supabase mientras corre |
| `graphify` no se encuentra | `~/.local/bin` debe estar en el PATH (`uv tool update-shell`) |

## 6. Cómo se quita

```bash
uv tool uninstall graphifyy
python -m pip uninstall uv
rm -rf graphify-out
```

Después:
- borrar `.graphifyignore`;
- quitar la línea `/graphify-out/` de `.gitignore`;
- quitar la sección «Graphify» de `CLAUDE.md` y la fila 35 de
  `docs/README.md`.

`graphify uninstall` no hace falta, porque nunca se corrió `graphify
install`.
