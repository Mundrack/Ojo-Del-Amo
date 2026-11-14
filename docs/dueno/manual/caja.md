# Caja · Manual del dueño

Los turnos de caja: abrir con un fondo, cobrar en efectivo dentro del turno
y cerrar contando. Está en **Gerencia → Caja** y se enciende en
Configuración → Módulos («Turnos de caja»).

![Gerencia → Caja, con el módulo apagado y las alertas de caja](capturas/caja.jpg)

## Lo que ves

- **Los turnos de los últimos 60 días:** la sucursal, la caja, quién y
  cuándo. Los abiertos dicen «Abierto»; los cerrados, «Esperado · contado ·
  diferencia» y si están por revisar o revisados.
- **Mi turno:** tu caja, desde qué hora, el fondo y cuántos cobros en
  efectivo llevas. A quien cuenta no se le muestra cuánto debería haber.
- **Las alertas de caja:** se abren cuando una persona anula pedidos en
  efectivo o cierra con faltante varias veces en pocos días. Los faltantes
  no se descuentan del sueldo: se conversan. **«Marcar revisada»** deja la
  nota de lo que hablaste.
- **«Cuenta eliminada»:** en un turno, una alerta o una anulación, quiere
  decir que la cuenta de esa persona ya no existe (por ejemplo, la de un ex
  empleado que se retiró al cumplirse su plazo de conservación). Lo que hizo
  se sigue viendo.

## Lo que haces

1. **Abrir el turno:** eliges la caja y escribes el fondo inicial. Desde ahí,
   lo que cobras en efectivo entra en tu turno. Si el fondo no coincide con
   lo que se contó al cerrar el turno anterior de esa caja, el aviso lo dice
   y el turno queda «Por revisar».
2. **Entradas y salidas** de efectivo durante el turno, con su motivo. Las
   autoriza otra persona si una sola pasa del umbral (50 USD de fábrica; tú
   lo cambias en esta pantalla) o si las salidas y los retiros del turno,
   sumados, pasan de él. También una salida o un retiro mayor que lo que
   debería haber en la caja, aunque sea chico: el cajero no ve cuánto hay
   (el conteo es ciego) y la ve «por autorizar». Mientras espera, no se
   descuenta. Autorizas tú o quien tenga el permiso «Supervisar
   la caja» en esa sucursal (ningún rol de fábrica lo trae; dáselo a un rol
   propio si alguien más debe autorizar). En la lista de lo que espera
   autorización, una salida o un retiro que dejaría la caja con menos de lo
   que debería tener lo dice («Si lo autorizas, la caja queda con menos de
   lo que debería tener…»), sin decir cuánto hay; lo calcula al abrir la
   pantalla, con lo que entró y salió hasta ese momento.
3. **Cerrar el turno:** cuentas el efectivo sin ver la cifra esperada
   («conteo ciego») y escribes lo contado. Si no cuadra, te pide contar otra
   vez («No cuadra. Vuelve a contar con calma: es el último intento.»); con
   el segundo conteo se cierra y queda el faltante o el sobrante. Si la
   diferencia pasa de 5 USD (de fábrica), el turno queda «Por revisar».
   **Una mesa (o un pedido) sin cobrar no te impide cerrar** (tu regla del
   30-oct): pasa al turno siguiente, la cobra quien la cobre y ese efectivo
   entra en el turno de quien cobra, no en el tuyo. Antes de contar, la
   pantalla dice cuántos pedidos tuyos siguen sin cobrar; al cerrar, el aviso
   dice cuántos pasan y quedan anotados en la bitácora del cierre (Gerencia →
   Bitácora, área Caja: «Cerró un turno de caja»). Si prefieres cobrarlos tú,
   cóbralos antes de contar.
4. **Cierre forzado:** si alguien se fue sin cerrar, tú u otra persona con
   «Supervisar la caja» en esa sucursal lo cierra con el efectivo contado y
   el motivo. RRHH da el permiso temporal de caja, pero no autoriza ni
   cierra turnos. También dice y anota cuántos pedidos sin cobrar de ese
   turno pasan al siguiente.

## Qué hacer si…

| Aviso | Qué hacer |
| --- | --- |
| «Los turnos de caja están apagados. El dueño los enciende en Configuración → Módulos.» | Enciéndelos ahí. |
| «Ya tienes un turno abierto: ciérralo antes de abrir otro.» | Cierra el tuyo primero. |
| «Esa caja ya tiene un turno abierto.» | Elige otra caja o pide que cierren ese turno. |
| «No tienes permiso de caja en esa sucursal.» | Tu rol no tiene la caja de esa sucursal. |
| «Elige una caja activa y escribe el fondo inicial.» | Falta la caja o el fondo. |
| «Escribe el efectivo contado y el motivo del cierre.» | En un cierre forzado se piden los dos. |
| «Pedidos sin cobrar: N. No impiden cerrar: pasan al turno siguiente y los cobra quien los cobre, en su turno.» | No tienes que hacer nada: cuenta y cierra. Si prefieres cobrarlos tú, cóbralos antes de contar. Al cerrar, el aviso dice cuántos pasaron («Turno cerrado. Pedidos sin cobrar que pasan al turno siguiente: N…»). |
| «Hay un movimiento esperando autorización.» | Que otra persona autorice o rechace la entrada o salida antes de cerrar. |
| «Abre tu turno de caja en esta sucursal antes de cobrar en efectivo.» (en Órdenes) | Abre tu turno y vuelve a cobrar. |
| «El turno de caja del cobro ya cerró y su efectivo ya se contó…» (al corregir un cobro) | Ese turno ya se contó y no se reescribe: la corrección de la forma de pago va con el contador. Mientras el turno siga abierto, «Corregir el cobro» saca (o mete) el pedido del turno y el cierre lo espera así. |

## Más detalle

- [Órdenes](ordenes.md) (el cobro) · [Recorrido con datos de prueba](../guias/recorrido-con-datos-de-prueba.md) (§3)
