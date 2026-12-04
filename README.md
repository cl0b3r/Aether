# Aether
Trabajo de fin de grado para 2ºASIR

# Aether · Estructura en disco del núcleo (v3.1)

Documento para el equipo. Explica qué hace cada directorio y archivo del núcleo de Aether y cómo encajan entre sí.

> **Estado:** diseño preliminar. Los puntos marcados como **[Pendiente]** aún no están decididos y se listan al final.

**Cambios respecto a la v3:** `modules.json` pasa a `/etc/aether/`; se decide dónde va la configuración de los módulos; se definen las dependencias entre módulos.

---

## 1. Idea general

Aether tiene tres tipos de piezas:

- **El demonio (núcleo):** un programa que corre siempre en segundo plano gestionado por systemd. Es el único que ejecuta acciones.
- **Los clientes:** la **CLI** (herramienta de terminal en la misma máquina) y los **agentes** (programas instalados en los servidores externos). Piden cosas al demonio, pero no tocan ningún servicio por su cuenta.
- **Los módulos:** funcionalidades que se pueden activar o desactivar (logs, configuración, automatización). Usan scripts de bash para actuar sobre Apache, OpenLDAP y OpenVPN.

Regla de oro: **nadie modifica un servicio directamente. Todo pasa por el núcleo.**

```
   CLI (local)                 Agentes (servidores externos)
       │                                   │
  socket UNIX                      conexión por red [Pendiente]
       │                                   │
       └───────────────┬───────────────────┘
                       ▼
              Núcleo (demonio)
                       │
                  Módulos activos
                       │
                scripts de bash
                       │
        Apache · OpenLDAP · OpenVPN/PKI
```

---

## 2. Árbol completo

```
/opt/aether/                      código (solo lectura en uso normal)
├── bin/aether
├── core/
│   ├── daemon/
│   │   ├── main.py
│   │   ├── server.py
│   │   ├── agents.py
│   │   ├── auth.py
│   │   └── protocol.py
│   ├── registry.py
│   ├── lifecycle.py
│   ├── config.py
│   └── log.py
├── cli/
│   ├── main.py
│   └── commands/
├── agent/
│   ├── main.py
│   └── connection.py
├── modules/
│   ├── logs/
│   │   └── module.json
│   ├── config/
│   │   └── module.json
│   └── automation/
│       └── module.json
└── scripts/

/usr/local/bin/aether  →  /opt/aether/bin/aether
/etc/aether/
├── aether.conf
└── modules.json
/run/aether/aether.sock
/var/log/aether/
```

---

## 3. `/opt/aether/` · El código

Es la carpeta principal. Contiene todo el código de Aether. Es **código que no cambia en uso normal**: el demonio no escribe aquí.

### `bin/aether`
Punto de entrada de la CLI. Es el archivo que se ejecuta cuando alguien escribe `aether` en la terminal.

### `core/` · El núcleo

Lógica central de Aether.

#### `core/daemon/` · Todo lo relativo al demonio

| Archivo | Función |
|---|---|
| `main.py` | Arranca el demonio y mantiene el bucle principal. Es lo que systemd ejecuta. |
| `server.py` | Escucha las conexiones entrantes (CLI y agentes) y reparte cada petición. |
| `agents.py` | Lleva el control de los agentes conectados: quién está conectado, cuándo se conectó y si responde. |
| `auth.py` | Comprueba la identidad de cada agente: valida su clave antes de aceptar nada de él. |
| `protocol.py` | Define el «idioma» de los mensajes: tipos, campos, validación y códigos de error. No ejecuta acciones. |

#### Archivos de `core/`

| Archivo | Función |
|---|---|
| `registry.py` | Descubre los módulos disponibles en `modules/`, lee su `module.json` y comprueba sus dependencias. |
| `lifecycle.py` | Ejecuta las acciones de activar, desactivar y consultar el estado de un módulo. |
| `config.py` | Lee y escribe `/etc/aether/modules.json`. Valida la configuración **antes** de aplicarla. |
| `log.py` | Registro propio del núcleo (qué ha hecho y qué errores han ocurrido). |

### `cli/` · La herramienta de administración

Cliente de terminal escrito en Python con `argparse`. No administra servicios: interpreta el comando del usuario, se lo envía al demonio y muestra la respuesta.

| Elemento | Función |
|---|---|
| `main.py` | Define los comandos disponibles y los despacha. |
| `commands/` | Un archivo por grupo de comandos (módulos, estado, configuración). Añadir un comando nuevo es añadir un archivo aquí. |

### `agent/` · El agente de los servidores externos

Es el **daemon cliente** que se instala en cada servidor externo. Se conecta al núcleo de Aether para que ese servidor quede bajo su gestión.

| Archivo | Función |
|---|---|
| `main.py` | Arranca el agente en el servidor externo. |
| `connection.py` | Gestiona la conexión con el núcleo, incluida la reconexión si se corta. |

### `modules/` · El código de los módulos

Aquí vive **solo el código** de cada módulo. Su configuración y su estado (activo o no) **no están aquí**, sino en `/etc/aether/modules.json`.

| Módulo | Función |
|---|---|
| `logs/` | Módulo de logs y avisos: lee los registros de Apache y OpenLDAP y genera alertas ante errores definidos. |
| `config/` | Módulo de configuración centralizada: cambia la configuración de los servicios y valida la sintaxis antes de aplicarla. |
| `automation/` | Módulo de automatización: crea usuarios LDAP, gestiona certificados y crea usuarios de OpenVPN con su PKI. |

Cada módulo contiene un archivo **`module.json`**, su «ficha de identidad». Declara el nombre, la versión, los servicios que gestiona y **de qué otros módulos depende**. El `registry.py` lee estas fichas al arrancar.

Cada módulo cumple el mismo contrato: sabe **activarse, desactivarse, informar de su estado y validar su configuración**. Así el núcleo los trata a todos igual sin saber qué hacen por dentro.

### `scripts/` · Scripts de bash

Scripts que actúan directamente sobre Apache, OpenLDAP y OpenVPN. Los módulos deciden **qué** hacer y llaman a estos scripts para **hacerlo**. Así se separa la lógica de la acción sobre el servicio.

---

## 4. `/etc/aether/` · Configuración y estado

### `aether.conf`
Configuración del propio núcleo (no de los módulos).

### `modules.json`
Archivo central de Aether. Tiene **dos secciones** separadas:

**Sección `servidores`:** los servidores externos conectados. Cada entrada lleva:

| Campo | Contenido |
|---|---|
| `id` | Identificador único del servidor |
| `servidor` | Nombre del servidor |
| `ip` | Dirección IP |
| `puerto` | Puerto de conexión |
| `clave` | Credencial con la que el agente se identifica |
| `activo` | `true` o `false` |

**Sección `modulos`:** una entrada por módulo (`logs`, `config`, `automation`). Cada entrada lleva:

| Campo | Contenido |
|---|---|
| `activo` | `true` o `false`. Es el estado del módulo. |
| `config` | La configuración propia de ese módulo. |

Reglas de este archivo:

- **Solo el demonio escribe en él.** La CLI y los agentes piden los cambios y el demonio los aplica. Así se evita que dos procesos lo corrompan a la vez.
- **Escritura segura:** el demonio escribe primero en un archivo temporal y lo renombra después, para que nunca quede a medias si algo falla.
- **Permisos estrictos:** como contiene claves, debe pertenecer al usuario del demonio y no ser legible por otros usuarios.

---

## 5. Dependencias entre módulos

Cada módulo declara en su `module.json` qué otros módulos necesita.

| Módulo | Depende de | Motivo |
|---|---|---|
| `logs` | Ninguno | Solo lee registros. Puede activarse solo. |
| `config` | Ninguno | Es la base: valida y aplica configuración. |
| `automation` | `config` | Crear usuarios LDAP y de OpenVPN exige que la configuración de esos servicios esté validada y aplicada. |

Reglas que aplica el núcleo:

1. **No se puede activar un módulo si alguna de sus dependencias está desactivada.** Ejemplo: `automation` no se activa si `config` está apagado.
2. **No se puede desactivar un módulo si otro módulo activo depende de él.** Ejemplo: no se apaga `config` mientras `automation` esté activo.
3. En ambos casos el núcleo rechaza la acción con un mensaje que indica qué módulo lo impide.

Orden lógico de activación: `config` → `automation`; `logs` en cualquier momento.

---

## 6. Otras rutas del sistema

| Ruta | Función |
|---|---|
| `/usr/local/bin/aether` | Enlace simbólico a `/opt/aether/bin/aether`. Permite escribir `aether` desde cualquier lugar de la terminal. |
| `/run/aether/aether.sock` | **Socket UNIX local.** Es la puerta por la que la CLI habla con el demonio dentro de la misma máquina. Se crea al arrancar el demonio y desaparece al reiniciar. Solo los usuarios del grupo `aether` deberían poder usarlo. |
| `/var/log/aether/` | Registros generados por el núcleo. |

Nota: no existe `/var/lib/aether/`. El estado de los módulos vive en `/etc/aether/modules.json`.

---

## 7. Cómo viaja una petición

Ejemplo: `aether module enable automation`

1. La CLI interpreta el comando y comprueba que está completo.
2. Se conecta al socket `/run/aether/aether.sock` y envía la petición.
3. El demonio valida el mensaje (`protocol.py`).
4. `registry.py` comprueba que el módulo existe y que sus dependencias (`config`) están activas.
5. `lifecycle.py` activa el módulo, que ejecuta su script de bash.
6. `config.py` marca el módulo como activo en `/etc/aether/modules.json`.
7. El demonio responde y la CLI muestra el resultado.

---

## 8. Seguridad

- La CLI solo puede pedir acciones que el demonio conoce. No existe la opción de ejecutar comandos arbitrarios.
- El socket pertenece al grupo `aether`.
- Todo mensaje pasa por `protocol.py` antes de actuar sobre nada.
- Cada agente se identifica con su clave (`auth.py`) antes de ser aceptado.
- `/opt/aether/` es de solo lectura en uso normal; lo que cambia en ejecución vive en `/etc/aether/`.
- El demonio debería funcionar con el mínimo privilegio posible.

---

## 9. Decisiones tomadas

| Decisión | Resultado |
|---|---|
| Ubicación de `modules.json` | `/etc/aether/modules.json` |
| Configuración de los módulos | Dentro de `modules.json`, en la sección `modulos`, separada de la lista de servidores |
| Dependencias entre módulos | `logs` y `config` independientes; `automation` depende de `config` |
| Formato de la ficha de cada módulo | `module.json` (en lugar de YAML, para no depender de una librería externa) |

---

## 10. Decisiones pendientes

1. **[Pendiente] Conexión de los agentes.** El socket UNIX solo sirve dentro de la misma máquina. Para que los agentes externos se conecten, el demonio necesita además una escucha por red (propuesta: TCP con TLS). Falta confirmarlo.
2. **[Pendiente] Quién inicia la conexión.** Falta decidir si la `ip` y el `puerto` de `modules.json` son los del agente (para reconocerlo) o los del núcleo al que debe conectarse.
3. **[Pendiente] Significado de «servidor».** Decidir si cada entrada es un servidor completo con varios servicios o un servicio concreto.
4. **[Pendiente] Protección de las claves.** Guardar claves en texto plano es un riesgo. Alternativas: permisos estrictos (`600`), guardar solo un hash o usar certificados (la PKI ya está en el MVP).
5. **[Pendiente] Ubicación de `protocol.py`.** La CLI, el núcleo y el agente deben compartir el mismo archivo. Propuesta: moverlo a una carpeta común, como `/opt/aether/common/`.
